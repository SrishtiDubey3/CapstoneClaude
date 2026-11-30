# Architecture — KAN-4
Based on: requirements.md (approved 2026-11-30, git hash-object 0fcca0c9025136d25be0c1b681da4071a2d5fb6f)
Revision: 2 (2026-11-30). Addresses design-review.md cycle 1 (hash 47f070a…, verdict FAIL), findings DR-1 to DR-10.
Status: DRAFT, for re-review (stage 3). Revision 1 (hash be580f4…, with DC-1 to DC-10 accepted) is INVALIDATED per approvals.md.

## Overview
DocSync is a single-run command-line tool written for **Windows PowerShell 5.1**, with no
dependencies beyond the built-in cmdlets. A thin entry script loads one PowerShell script module
(`DocSync`). The module is split into one file per component:

```
CLI script -> CLI adapter -> Sync engine -+-> Config (validation, credentials)
                                          +-> Existing-document reader (parse/validate)
                                          +-> GitHub / Jira / Confluence clients -> HTTP helper (single mock seam)
                                          +-> Document builder (pure) -> Markdown converter (pure)
                                          +-> Safe writer
                                          +-> Summary & output (JSON to stdout, diagnostics to stderr, exit code)
```

Key design points:
- **Separate layers (NFR-002, AC-011).** There are three layers: integrations (the three
  clients plus the HTTP helper), generation (the converter plus the builder, both pure functions
  that turn data into a string), and synchronization (the engine: merge, partial-failure rules,
  safe write).
- **One HTTP seam (NFR-003, AC-D5).** Every external request goes through
  `Invoke-DocSyncHttp`. Tests mock that one function, so they run without network access or real
  credentials.
- **One rich-text format.** Jira (REST v3) and Confluence (REST v2) are both asked for
  **Atlassian Document Format (ADF)** JSON. One small ADF-to-Markdown converter therefore serves
  both sources and applies the AC-D9 rules the same way. The vendor response shapes are
  Unverified (assumption); see "Verified Facts and Unverified Assumptions".
- **Machine-recognisable output (Q-001).** The generated document carries fixed HTML-comment
  marker lines. These identify the document as a DocSync document and delimit the three sections,
  so the tool can preserve failed-source sections exactly and never duplicate one.
- **Byte determinism (NFR-004, AC-D3).** Output is UTF-8 without BOM, with LF line endings, fixed
  section order and fixed labels. It contains no run-specific values. The file is replaced through
  a temp file in the same directory, and only when the bytes have changed and the target hasn't
  changed since the pre-check (DR-7).
- **No extras.** The design has no classes, no dependency-injection framework, no retry logic, no
  logging framework and no log file.

## Components

| ID | Component | File (under `src/DocSync/` unless noted) | Responsibility | Covers |
|---|---|---|---|---|
| C1 | Config | `Config.ps1` | Reads and validates the JSON configuration and applies the default timeout. Resolves the output path. Reads credential environment variables on request. Makes no network calls. | FR-001, NFR-001, AC-013, AC-D4, AC-D6, AC-D11 (credential lookup) |
| C2 | HTTP helper | `Http.ps1` | Sends one read-only GET with a timeout and TLS 1.2. Decodes the body as UTF-8 JSON. Maps every failure, including rate limiting and refused redirects, to a sanitized category. Never throws for HTTP or network errors. This is the only place `Invoke-WebRequest` is called. | FR-007, NFR-001, NFR-003, C-4, C-5, AC-003 |
| C3 | GitHub client | `GitHubClient.ps1` | Fetches the repository metadata and README and returns a GitHub record or a failure. | FR-002, FR-007, AC-009, AC-002, AC-003, AC-D11 |
| C4 | Jira client | `JiraClient.ps1` | Fetches the issue's key, summary, status, description and the optional acceptance-criteria field, and returns a Jira record or a failure. | FR-003, FR-007, AC-014, AC-003, AC-D11 |
| C5 | Confluence client | `ConfluenceClient.ps1` | Fetches the page title and its ADF body, and returns a Confluence record or a failure. | FR-004, FR-007, AC-010, AC-003, AC-D11 |
| C6 | Markdown converter | `MarkdownConverter.ps1` | Pure functions: ADF to Markdown (applying the fidelity rules), extracting a labelled ADF section, normalizing Markdown, demoting README headings and neutralizing markers (case-insensitive). | FR-005, NFR-004, AC-D9, AC-D10 (section extraction), AC-D3 |
| C7 | Document builder | `DocumentBuilder.ps1` | Pure functions: render each section body from a record, render the `Source unavailable` placeholder, assemble the whole document, parse and validate an existing document, and apply the acceptance-criteria precedence. | FR-003, FR-005, FR-006, NFR-004, AC-001, AC-002, AC-005, AC-D3, AC-D10, Q-001 |
| C8 | Sync engine | `SyncEngine.ps1` | Orchestrates one run in this order: config, output-path pre-check, sources, merge, guarded safe write. Applies the partial-failure and all-failed rules. Returns a result object and does no stdout I/O. | FR-006, FR-007, AC-003, AC-004, AC-005, AC-006, AC-012, AC-D7, AC-D8 |
| C9 | Summary & output | `Output.ps1` | Builds the summary object, serializes it to JSON, maps the outcome to an exit code, and provides the only stdout writer and the only stderr writer. | FR-008, NFR-001, AC-015, AC-D1, AC-D6, AC-D7 |
| C10 | CLI | `Cli.ps1` (`Invoke-DocSyncCli`) and `src/Sync-Documentation.ps1` | Runs once: calls the engine, writes exactly one JSON document to stdout and returns the exit code. The entry script only imports the module and calls `exit`. | FR-001 (Q-010), FR-008, AC-D1, AC-D2 |
| — | Module loader | `DocSync.psm1` | Dot-sources C1 to C10 in a fixed order and exports the public functions. Has no logic. | NFR-002 |

Dependency direction: C10 -> C8 -> {C1, C3, C4, C5, C7, C9}; C3/C4/C5 -> C2 and C1 (credentials);
C7 -> C6. C6 and C7 never call C2. The clients never call C6 or C7. No cycles. Revision 2 adds no
components.

## Technology Choices

| Choice | Rationale | Alternatives rejected |
|---|---|---|
| **Windows PowerShell 5.1** (Desktop 5.1.26100.9818, installed; VERIFIED E1) | Preferred by the story (C-1) and the human. Installed on the target machine. Has every capability needed: REST calls, JSON and file I/O. No concrete blocker was found. | PowerShell 7 (`pwsh`): not installed (E1), and nothing may be installed. Python or Node: they add a runtime and go against C-1. |
| **Built-in cmdlets and .NET Framework only:** `Invoke-WebRequest -UseBasicParsing`, `ConvertFrom-Json`, `ConvertTo-Json`, `[System.IO.File]`, `[System.Text.UTF8Encoding]` | No new dependencies (human guideline; CLAUDE.md Simplicity rule). | Third-party HTTP, JSON or Markdown modules: these are unnecessary and not allowed. |
| **`Invoke-WebRequest` (not `Invoke-RestMethod`) inside C2** | It gives access to the status code, the response headers and the raw bytes. PS 5.1 decodes `.Content` as ISO-8859-1 when the response has no charset (VERIFIED E8), so C2 decodes `RawContentStream` (VERIFIED E7) as UTF-8 itself and then calls `ConvertFrom-Json`. `-UseBasicParsing` avoids the IE engine dependency. | `Invoke-RestMethod`: its JSON auto-parsing hides the raw bytes and the status code, and gives less control over encoding. |
| **Pester 5.7.1** (installed in the user module path; VERIFIED E1, E3) | Supports PS 5.1 and is mature and widely documented. Provides `Mock -ModuleName`, `Should -Invoke`, `TestDrive` and `New-PesterConfiguration` (`Run.Exit`), which cover every testing need here. | Pester 3.4.0 (built in): obsolete syntax, no `Should -Invoke`, weaker mock scoping. Pester 6.2.0: a newer major version with breaking changes and less established guidance. Nothing in it is needed, so the stable 5.x line has lower risk. |
| **How Pester is pinned** | Autoload picks 6.2.0 (VERIFIED E2). `tests/Run-Tests.ps1` therefore runs `Import-Module Pester -RequiredVersion 5.7.1 -Force` and then `Invoke-Pester -Configuration (New-PesterConfiguration ...)`, with `Run.Exit = $true`. Each `*.Tests.ps1` also starts with a `BeforeAll` guard that throws if `(Get-Module Pester).Version -ne [version]'5.7.1'`. | `#Requires -Modules` in each test file: this conflicts when another Pester version is already loaded in the session. |
| **Execution policy: process-scoped bypass only (DR-3)** | The effective policy on the target machine is Restricted (VERIFIED E4). Without a bypass, `powershell.exe -File` refuses to run and exits 1 with empty stdout, and Pester 5.7.1 won't import (VERIFIED E5). Every documented invocation therefore passes `-ExecutionPolicy Bypass` on the `powershell.exe` command line. That affects only the launched process and changes nothing persistently. **No script or document calls `Set-ExecutionPolicy`, and the machine and user policies are never changed.** | Changing the CurrentUser or LocalMachine policy: forbidden by the human. Signing the scripts: needs certificate infrastructure, which is disproportionate. |
| **ADF for rich text:** Jira REST **v3** `description`, Confluence REST **v2** `body-format=atlas_doc_format` (endpoint and shape: Unverified (assumption)) | Both sources return the same structured JSON tree. One recursive converter handles headings, lists, links, code, tables, and the macro, image and mention nodes, with no regular-expression parsing of markup. Recognising a bold label (AC-D10) becomes a structural check. | Jira v2 wiki markup: needs a regex parser, and `*` is ambiguous between bold and a bullet. Jira `renderedFields` HTML, and Confluence `storage` or `view` HTML/XHTML: PS 5.1 has no robust HTML parser, and storage XHTML fails `[xml]` parsing on entities such as `&nbsp;` and on `ac:`/`ri:` namespaces. Two converters would also be needed. |
| **GitHub REST** `api.github.com`: `/repos/{o}/{r}` and `/repos/{o}/{r}/readme` (JSON, base64 content; Unverified (assumption)) | Every response is JSON, so all mocks share one shape. The README is decoded with `[Convert]::FromBase64String` (which handles embedded LF, VERIFIED E20) and then UTF-8. | The raw README media type: non-JSON responses would need a second code path in C2. |
| **No retries** | Q-005 says complex retries are not required. A run is manual and can simply be repeated. Retries would add timing non-determinism to tests. Rate limiting is reported (`rate_limited`) but never retried, and `Retry-After` is not honoured. | Retry with backoff: not justified. |
| **Script module plus functions (no classes)** | Simplest structure that Pester can mock and test function by function. | PS classes: they can't be reloaded within a session and are awkward to mock. A DI framework: over-engineering. |

## Verified Facts and Unverified Assumptions
**VERIFIED** means it was checked locally on PS 5.1 by the stage-3 design review; the evidence
IDs refer to design-review.md, "Local verification evidence". **Unverified (assumption)** means
it can't be confirmed offline, and must be checked at Review or Verification against current
vendor documentation or a live read-only call by the operator. This architecture ran no checks
itself.

| Fact | Status |
|---|---|
| PS 5.1.26100.9818 Desktop; no `pwsh`; Pester 3.4.0, 5.7.1 and 6.2.0 installed | VERIFIED E1 |
| Pester autoload picks 6.2.0; the 5.7.1 pin works; `Mock -ModuleName`, `Should -Invoke` and `Run.Exit` are available | VERIFIED E2, E3 |
| Effective execution policy is Restricted; `-ExecutionPolicy Bypass` is required for `-File` and for importing Pester | VERIFIED E4, E5 |
| `Invoke-WebRequest` has `UseBasicParsing`, `MaximumRedirection` and `TimeoutSec`; non-2xx throws | VERIFIED E6 |
| `RawContentStream` is available; UTF-8 decoding of it is correct where `.Content` mis-decodes | VERIFIED E7, E8 |
| 429 and 403 responses arrive as a `WebException` whose `Response` exposes the status, `Retry-After` and `X-RateLimit-Remaining` | VERIFIED E9, E10 |
| A timeout arrives as a `WebException` with Status `Timeout` | VERIFIED E11 |
| A 3xx with `-MaximumRedirection 0` throws `InvalidOperationException` with no status code, and the target isn't requested | VERIFIED E12 |
| `[IO.File]::Replace(t, x, $null)` throws; `[NullString]::Value` as the backup argument works; a read-only target gives `UnauthorizedAccessException` with the target unchanged | VERIFIED E13, E14, E15 |
| `[IO.File]::Move` onto an existing file throws and leaves the existing file unchanged | VERIFIED E16 |
| `ConvertFrom-Json` types (Int32/Decimal/Double/Boolean/String/null/Int64); duplicate-case keys throw; recursion limit about 100; 5 MB OK | VERIFIED E17, E18, E19 |
| `ConvertTo-Json -Depth 5 -Compress` keeps order and arrays; default depth stringifies nested objects | VERIFIED E21 |
| Strict UTF-8 decoding throws on invalid bytes | VERIFIED E22 |
| PS `-eq`, `-like` and `-replace` are case-insensitive; .NET string methods are case-sensitive | VERIFIED E23 |
| `core.autocrlf=true`; `.gitattributes` covers only `*.sh`; no git hooks installed; the secret scan is a Claude Code `PreToolUse` hook | VERIFIED E24 |
| GitHub: `/repos/{o}/{r}` and `/readme` response shapes (base64 `content`, `encoding`); `X-GitHub-Api-Version: 2022-11-28`; README 404 when absent; README size limits; rate limiting via 429, or via 403 with `X-RateLimit-Remaining: 0`/`Retry-After` | Unverified (assumption) |
| GitHub fine-grained PAT permission names (Metadata and Contents, read-only) | Unverified (assumption) |
| Jira REST v3 `issue/{key}?fields=...` returns `key`, `fields.summary`, `fields.status.name` and ADF `fields.description`; unknown field IDs in `fields=` are ignored; a custom field's value shape (string or ADF) | Unverified (assumption) |
| Confluence REST v2 `pages/{id}?body-format=atlas_doc_format` returns `title` and `body.atlas_doc_format.value` as a JSON string | Unverified (assumption) |
| Atlassian rate limiting via 429 with `Retry-After` | Unverified (assumption) |
| Atlassian scope names `read:jira-work` and `read:page:confluence`; the gateway URLs `https://api.atlassian.com/ex/jira/<cloudId>` and `https://api.atlassian.com/ex/confluence/<cloudId>` (+ `/wiki/api/v2`); Basic `email:token` with scoped tokens through the gateway | Unverified (assumption) |
| ADF node and mark names in the C6 mapping table | Unverified (assumption) |
| KAN-4's description labels its criteria with an all-bold `Acceptance criteria:` paragraph | Stated in requirements.md Notes (b); the exact ADF shape is Unverified (assumption) |
| TLS 1.2 negotiation with the vendor endpoints | Unverified (assumption): no vendor network calls were made |
| `[IO.File]::Replace` atomicity and its rare partial-failure states (see C8) | Unverified (assumption), based on the Win32 `ReplaceFile` documentation; only E13 to E15 are verified |

## Proposed Directory Structure

```
src/
  Sync-Documentation.ps1          # C10 entry script (thin)
  DocSync/
    DocSync.psm1                  # loader: dot-sources the files below, exports functions
    Config.ps1                    # C1
    Http.ps1                      # C2
    GitHubClient.ps1              # C3
    JiraClient.ps1                # C4
    ConfluenceClient.ps1          # C5
    MarkdownConverter.ps1         # C6
    DocumentBuilder.ps1           # C7
    SyncEngine.ps1                # C8
    Output.ps1                    # C9
    Cli.ps1                       # C10 (Invoke-DocSyncCli)
docsync.config.example.json       # credential-free example (AC-D4); outputPath "project-documentation.md"
tests/
  Run-Tests.ps1                   # pins Pester 5.7.1, runs unit and integration suites
  TestHelpers.ps1                 # fixture loader, network guard, env-var save/restore, sentinel secrets
  unit/
    Config.Tests.ps1
    Http.Tests.ps1
    GitHubClient.Tests.ps1
    JiraClient.Tests.ps1
    ConfluenceClient.Tests.ps1
    MarkdownConverter.Tests.ps1
    DocumentBuilder.Tests.ps1
    SyncEngine.Tests.ps1
    Output.Tests.ps1
  integration/
    Sync.Integration.Tests.ps1    # full run in-process: mocked HTTP, TestDrive
    Cli.Process.Tests.ps1         # real powershell.exe process for the cases that need no HTTP
  fixtures/
    github/  jira/  confluence/   # synthetic JSON responses in the assumed vendor shapes (no real data or secrets)
    expected/                     # golden Markdown documents, stored with LF
```

All PowerShell source files stay **ASCII-only**, because PS 5.1 reads BOM-less files as ANSI
and any non-ASCII literal would be corrupted.

**Changes documented for implementation.** These are not made in this stage.
- **`.gitattributes` (DR-4).** Add the line `tests/fixtures/** -text`. With `core.autocrlf=true`
  (E24), golden files would otherwise be checked out with CRLF, and the byte-exact comparisons
  for AC-D3, AC-005 and AC-D5 would fail on a fresh clone. `-text` stores and checks out the
  fixture bytes unchanged. Golden files must be authored with LF and no BOM. The existing
  `*.sh text eol=lf` line stays.
  - Optional: `project-documentation.md text eol=lf` for the example output file, if it is ever
    committed. This needs separate approval.
- **README usage section (DR-3, DR-7).** It covers:
  - the exact command, including `-ExecutionPolicy Bypass`
  - that exit 1 with **empty stdout** is a host or launch failure (for example, execution policy),
    not a DocSync partial result
  - that DocSync owns the whole output file: edits inside sections are replaced when that source
    next succeeds, and text outside the markers is discarded on every write
  - that DocSync must not run concurrently against the same output file

## Data Flow

### Configuration (C1) — file format
The file is flat JSON. The key names follow the approved wording (`jiraAcceptanceCriteriaField`
from Q-015, `timeout` from AC-D6).
```json
{
  "githubOwner": "example-org",
  "githubRepository": "example-repo",
  "jiraBaseUrl": "https://example.atlassian.net",
  "jiraIssueKey": "KAN-4",
  "jiraAcceptanceCriteriaField": "customfield_10042",
  "confluenceBaseUrl": "https://example.atlassian.net",
  "confluencePageId": "123456",
  "outputPath": "project-documentation.md",
  "timeout": 30
}
```
`jiraAcceptanceCriteriaField` and `timeout` are optional. Every other key is mandatory. The
validation rules are listed under Interfaces & Contracts (C1).

### One run (C8 orchestrates; numbered steps)
```
 1. C10 receives -ConfigPath. C8 calls C1 Read-DocSyncConfig.
      invalid -> outcome config_invalid, all sources not_attempted, no HTTP, no file I/O on output -> exit 3
 2. C8 reads the output path (Read-ExistingOutput):
      absent                          -> Existing = none
      present, valid DocSync document -> Existing = { Bytes, Sections{github,jira,confluence} }
      present, anything else (not a DocSync document, empty, unreadable, undecodable)
                                      -> outcome output_refused, all sources not_attempted,
                                         no HTTP, file untouched -> exit 3 (DC-1)
 3. For each source in fixed order github, jira, confluence:
      C1 credential lookup -> missing or empty -> failure missing_credential (no request)
      client -> C2 GET(s) -> record | failure{category}
      Any unexpected exception inside one source -> failure unexpected_error; the remaining sources continue.
 4. successes = 0 -> outcome failed, output not touched (not created if absent, A-1) -> exit 2
 5. Section bodies (C7, pure):
      success                       -> New-<Source>SectionBody(record)       (uses C6)
      failure + Existing valid      -> Existing.Sections[source] (verbatim)
      failure + no Existing         -> New-UnavailableSectionBody(source)    ("Source unavailable")
 6. C7 New-DocSyncDocument(bodies) -> string -> C6 normalize -> UTF-8 (no BOM) bytes
 7. bytes == Existing.Bytes -> no write (outputUpdated = false)
    otherwise              -> Write-DocSyncFileSafely (guard re-check, temp file in same dir, replace or move)
                              target changed since step 2, or write failure
                                -> outcome output_write_failed, original intact -> exit 2 (DC-5)
 8. outcome = success (3 ok) | partial (1-2 ok) -> exit 0 | 1
 9. C10 writes one JSON summary line to stdout and returns the exit code; diagnostics went to stderr along the way.
```

### Source requests (all `GET`, read-only)
Every endpoint path, query parameter and response field below is **Unverified (assumption)**.

| Source | Request | Fields used | Optional (missing -> `Not Available`) | Mandatory (missing -> `invalid_response`) |
|---|---|---|---|---|
| GitHub | `https://api.github.com/repos/{owner}/{repo}` | `description`, `default_branch` | description, default branch | response is a JSON object |
| GitHub | `https://api.github.com/repos/{owner}/{repo}/readme` | `content` (base64), `encoding` | README (HTTP 404 means Not Available, DC-7) | `encoding = base64` and decodable when HTTP 200 |
| Jira | `{jiraBaseUrl}/rest/api/3/issue/{key}?fields=summary,description,status[,{acField}]` | `key`, `fields.summary`, `fields.status.name`, `fields.description` (ADF), `fields.{acField}` | description, acceptance criteria | `key`, `summary`, `status.name` |
| Confluence | `{confluenceBaseUrl}/wiki/api/v2/pages/{id}?body-format=atlas_doc_format` | `title`, `body.atlas_doc_format.value` (a JSON string that holds ADF) | body | `title` (and the body string, if present, must parse as JSON) |

The repository name shown in the document is the configured `owner/repo`, which is
deterministic.

### Generated document format (C7) — the Q-001 markers
```
<!-- docsync:document v1 -->
# Project Documentation

<!-- docsync:section github:begin -->
## GitHub Repository

- **Repository:** example-org/example-repo
- **Default branch:** main

### Description

<text | Not Available>

### README

<demoted README Markdown | Not Available>
<!-- docsync:section github:end -->

<!-- docsync:section jira:begin -->
## Jira Issue

- **Key:** KAN-4
- **Summary:** ...
- **Status:** To Do

### Description

<converted ADF | Not Available>

### Acceptance Criteria

<converted ADF or field text | Not Available>

> Note: Some source content (macros, images or mentions) was omitted during conversion.
<!-- docsync:section jira:end -->

<!-- docsync:section confluence:begin -->
## Confluence Page

- **Title:** ...

### Content

<converted ADF | Not Available>
<!-- docsync:section confluence:end -->
```
- The omission note is fixed text (A-8). It appears at the end of a section only when that
  section's conversion actually dropped something. It depends only on the source data, so the
  output stays deterministic.
- A failed source with no earlier content gets the body `## <Section title>`, a blank line and
  `Source unavailable`, between the same markers. A-5 applies: this is still a valid document.
- Every heading in converted content and the README is demoted by 3 levels and capped at
  `######`. The document therefore keeps H1 for the title, H2 for each source section and H3 for
  fields.

### Byte-level output rules (NFR-004, AC-D3)
- UTF-8 **without BOM**, written with `New-Object System.Text.UTF8Encoding($false)` and
  `[IO.File]::WriteAllBytes`. `Set-Content` and `Out-File` are never used, because their PS 5.1
  defaults are UTF-16LE or ANSI.
- **LF** line endings only. Output ends with exactly one `\n`.
- Normalization (C6) applies outside fenced code blocks: CRLF and CR become LF, U+FEFF is
  removed, trailing whitespace is stripped, and runs of blank lines collapse to one. Leading and
  trailing blank lines of a body are trimmed. Inside fences only CRLF/CR become LF.
- There are no timestamps, run IDs, durations, paths, counts or summary values anywhere in the
  Markdown (Q-009, Q-011, AC-D1).

## Interfaces & Contracts
All functions are advanced functions with `[CmdletBinding()]`. Each module file sets
`$ErrorActionPreference = 'Stop'` for its function scopes. Records are `[ordered]` hashtables.
Arrays coming from `ConvertFrom-Json` are always wrapped as `@(...)`, because of the PS 5.1
single-element and null behaviour.

### C1 Config
- `Read-DocSyncConfig -Path <string>` returns `@{ IsValid=<bool>; ErrorFields=<string[]>; Config=<ordered> }`.
  - `Config` keys: `GitHubOwner`, `GitHubRepository`, `JiraBaseUrl`, `JiraIssueKey`,
    `JiraAcceptanceCriteriaField` (or `$null`), `ConfluenceBaseUrl`, `ConfluencePageId`,
    `OutputPath` (absolute), `TimeoutSec` (`[int]`).
  - The function never throws for bad input. A missing, unreadable or non-JSON file returns
    `ErrorFields = @('configFile')`.
- **Validation rules.** Any failure gives exit 3. Items marked with an asterisk are detail
  choices that are listed in DC-8.
  - The top level must be a JSON object. Unknown keys are ignored, and a stderr warning names the
    key without its value.*
  - `githubOwner` must match `^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$`. `githubRepository` must match
    `^[A-Za-z0-9._-]{1,100}$` and must not be `.` or `..`.
  - `jiraBaseUrl` and `confluenceBaseUrl` must be absolute `https` URIs with no user-info, query
    or fragment.* A trailing `/` is trimmed. No user-info means no credentials can be embedded in
    a URL (AC-D4).
  - `jiraIssueKey` must match `^[A-Z][A-Z0-9_]+-[1-9][0-9]*$`.
  - `confluencePageId` must be a JSON string matching `^[1-9][0-9]*$`.
  - `jiraAcceptanceCriteriaField`: absent or `null` means not configured. Otherwise it must be a
    non-empty string matching `^[A-Za-z0-9_.]+$`.
  - `outputPath`: a non-empty string. A relative path resolves against the **config file's
    directory**, so the result doesn't depend on the current directory.* The parent directory
    must exist.* The path must not be an existing directory.*
  - `timeout`: when absent, 30. When present it must be a JSON number (`[int]`, `[long]`,
    `[double]` or `[decimal]`; never `[bool]` or `[string]`) that is a whole number
    (`[math]::Floor(v) -eq v`) and lies within 1 to 300 inclusive. It is then cast to `[int]`.
    Values such as 2.5 are rejected (DC-4). The type mapping is VERIFIED (E17).
- `Get-DocSyncCredential -Name <string>` returns the environment variable's value, or `$null`
  when it is unset, empty or only whitespace. It never echoes the value.

### C2 HTTP helper (the mock seam)
- `Invoke-DocSyncHttp -Uri <string> -Headers <hashtable> -TimeoutSec <int>` returns either
  `@{ Ok=$true; StatusCode=<int>; Body=<object> }` or
  `@{ Ok=$false; StatusCode=<int or $null>; Category=<enum>; Detail=<fixed diagnostic token or $null> }`.
  - Before each call it sets
    `[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12`.
    This is idempotent.
  - It calls `Invoke-WebRequest -UseBasicParsing -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -Headers $Headers -UserAgent 'DocSync'`.
    `-MaximumRedirection 0` means redirects are never followed, so credentials are never sent to
    a redirect target (VERIFIED E12).
  - Decoding: UTF-8 from `RawContentStream`, then `ConvertFrom-Json`. A parse failure becomes
    `invalid_response`.
  - **Exception handling (DR-2, DR-5).** Non-2xx responses throw (VERIFIED E6).
    - On a `WebException` that has a `Response`, C2 reads the status code. It also computes
      `$isRateLimited`: true when the status is 429, or when it is 403 and the response has either
      `X-RateLimit-Remaining` equal to `0` or any `Retry-After` header (headers readable:
      VERIFIED E9, E10). Header values are only compared, never stored or emitted.
    - On a `WebException` without a `Response`, C2 reads `WebException.Status`.
    - An `InvalidOperationException` thrown by `Invoke-WebRequest` is mapped to `api_error`,
      with `Detail = 'redirect_not_followed'` and `StatusCode = $null`. PS 5.1 raises this
      exception for a 3xx under `-MaximumRedirection 0` and exposes no status code (VERIFIED
      E12). The diagnostic says "redirect not followed or request not completed", because this
      exception type isn't exclusive to redirects.
- `Get-DocSyncFailureCategory -StatusCode <int?> -WebExceptionStatus <string?> -IsRateLimited <bool>`
  is a pure mapping. The rules are checked top to bottom:

| Condition | Category |
|---|---|
| credential env var missing or empty (decided in the client, before C2) | `missing_credential` |
| `IsRateLimited` (HTTP 429, or 403 with `X-RateLimit-Remaining: 0` or `Retry-After`) | `rate_limited` (added in revision 2, DR-2) |
| HTTP 401, 403 (not rate-limited) | `authentication_failed` |
| HTTP 404 | `not_found` |
| `WebExceptionStatus` `Timeout` (VERIFIED E11) | `timeout` |
| DNS, connect or TLS failure with no HTTP response | `network_error` |
| any other non-2xx (5xx, other 4xx), or an `InvalidOperationException` (refused redirect, E12) | `api_error` |
| body isn't JSON, or a mandatory field is missing | `invalid_response` |
| an unexpected exception while processing a source | `unexpected_error` |

These **nine** literal strings are the only failure information that leaves a client. No
exception messages, URLs, headers, header values or response bodies are passed on.

`rate_limited` is a sanitized failure category within the existing requirements. AC-003 lists
"API failure" as a source failure; AC-015 and AC-012 require "a sanitized failure category"
without fixing the set; AC-D11 requires a sanitized category. It is **not a new requirement**,
it changes no exit code (a rate-limited source is an ordinary source failure under AC-D7), and it
adds no retry. The human approved this category explicitly. I found no conflict with any
approved AC.

### C3, C4, C5 clients
- `Get-GitHubSource -Config <ordered>`, `Get-JiraSource -Config <ordered>` and
  `Get-ConfluenceSource -Config <ordered>` each return
  `@{ Source='github'|'jira'|'confluence'; Success=<bool>; FailureCategory=<enum or $null>; Data=<record or $null> }`.
- Records (raw values, not yet rendered):
  - GitHub: `@{ Repository; Description; DefaultBranch; Readme }`. The strings may be `$null`.
    `Readme` is the decoded Markdown.
  - Jira: `@{ Key; Summary; Status; Description; AcceptanceCriteriaField }`. `Description` is an
    ADF object or `$null`. `AcceptanceCriteriaField` is the raw field value, or `$null` when the
    field isn't configured or isn't returned.
  - Confluence: `@{ Title; Body }`. `Body` is an ADF object or `$null`.
- Headers are built inside the client from C1 credentials immediately before the call. They are
  never stored in the record or the result. The header names and values are Unverified
  (assumption).
  - GitHub: `Authorization: Bearer <token>`, `Accept: application/vnd.github+json`,
    `X-GitHub-Api-Version: 2022-11-28`.
  - Jira and Confluence: `Authorization: Basic base64(email:token)`, `Accept: application/json`.

### C6 Markdown converter (pure)
- `ConvertFrom-Adf -Document <object> -HeadingOffset <int>` returns `@{ Markdown=<string>; Omitted=<bool> }`.
- `Get-AdfLabelledSection -Document <object> -Label 'acceptance criteria'` returns an ADF `doc`
  holding the section's blocks, or `$null` (AC-D10 rule below).
- `ConvertTo-NormalizedMarkdown -Text <string>` returns a string (the normalization rules above).
- `Step-MarkdownHeading -Text <string> -Offset <int>` returns a string. It demotes ATX headings
  outside code fences and is used for the README.
- `Protect-DocSyncMarker -Text <string>` returns a string (DR-6).
  - It rewrites, **case-insensitively**, every match of `<!--\s*docsync:` in source-derived text,
    inserting a backslash before the colon: `-replace '(?i)(<!--\s*docsync):', '$1\:'`. The
    original letter case is kept. After this, no source-derived line can match the marker
    detection rule in C7, whatever its case or spacing.
  - The implementation must use the PowerShell operator with the explicit `(?i)`, not the .NET
    `String.Replace`, which is case-sensitive (VERIFIED E23).
- **ADF mapping (AC-D9).** The ADF node and mark names are Unverified (assumption). Items marked
  with an asterisk are listed in DC-10.

| ADF node or mark | Markdown |
|---|---|
| `doc`, `paragraph` | blocks separated by one blank line |
| `heading` (level n) | `#` repeated min(6, n + offset) times |
| `bulletList` / `orderedList` / `listItem` | `- ` / `1. 2. ...` (starting at `attrs.order`, default 1). Nested lists are indented to the width of the marker. |
| `codeBlock` | fenced block with `attrs.language`. The fence is lengthened if the content contains ``` |
| `text` with marks `strong`, `em`, `code`, `strike`, `link` | `**x**`, `*x*`, `` `x` ``, `~~x~~`, `[x](href)` (spaces become `%20`, `)` becomes `%29`). Other marks are ignored and their text kept. |
| `hardBreak` / `rule` | `\` followed by LF / `---` |
| `inlineCard`, `blockCard` (smart links) | `<url>` |
| `emoji` | `attrs.text`, falling back to `attrs.shortName` |
| `table` / `tableRow` / `tableHeader` / `tableCell` | GFM table. The first row is the header. Cell content is flattened to one line, with `\|` escaped. |
| `panel`, `expand`, `nestedExpand`, `blockquote`, `layoutSection`, `layoutColumn`* | the child content is rendered (blockquote as `> `) |
| `extension`, `bodiedExtension`, `inlineExtension` (Confluence macros), `status`, `date`, `placeholder`* | dropped; `Omitted = $true` |
| `media`, `mediaSingle`, `mediaGroup`, `mediaInline` (images and attachments) | dropped; `Omitted = $true` |
| `mention` | dropped; `Omitted = $true` |
| any other node type* | dropped; `Omitted = $true` |

- **AC-D10 label rule** (DC-2, widened by DR-9). The rule looks only at top-level blocks of the
  description and takes the first match in document order.
  - **Normalized label text:** the block's plain text, trimmed, with internal whitespace
    collapsed to one space, one trailing `:` removed, and compared case-insensitively. It must
    equal `acceptance criteria`.
  - **Label block:** either (a) a `heading` of any level whose normalized text matches, or (b) a
    `paragraph` whose normalized text matches and whose text nodes *all* carry the `strong` mark.
    The "all strong" check ignores text nodes that contain only whitespace and/or `:` characters.
    So `**Acceptance criteria:**` (KAN-4's form, per requirements.md Notes b) and
    `**Acceptance criteria**:` (colon outside the bold) both match.
  - **Section end:** the section runs from the block after the label up to the next block that
    ends it, or to the end of the description.
    - After a heading label, a heading of the same or a higher level ends the section.
    - After a bold label, any heading ends the section, and so does any other paragraph that
      meets the same "all strong" test (with the same ignorable nodes) and whose text ends in `:`
      (that is, the next bold label).
  - An empty section counts as not found.

### C7 Document builder (pure)
- `New-GitHubSectionBody -Data`, `New-JiraSectionBody -Data` and `New-ConfluenceSectionBody -Data`
  each return a body string, from `## ...` through the optional omission note.
- `New-UnavailableSectionBody -Source <string>` returns a string.
- `New-DocSyncDocument -Sections <ordered github,jira,confluence => body>` returns the full
  document string, in fixed order.
- `ConvertFrom-DocSyncDocument -Text <string>` returns `@{ IsValid=<bool>; Sections=<ordered> }`.
- `Select-JiraAcceptanceCriteria -Data -FieldConfigured <bool>` returns `@{ Markdown; Omitted }`
  or `Not Available`. It applies Q-015 in this order:
  1. If the field is configured and non-empty, use the field.
  2. Otherwise, use the labelled description section.
  3. Otherwise, the result is `Not Available`.

  A field value counts as non-empty when it is a string with non-whitespace content, or an ADF
  `doc` that converts to non-empty Markdown. Any other value type counts as empty, and a stderr
  diagnostic names only the field ID (DC-9).
- An optional value is "missing" when it is absent, `$null`, an empty or whitespace-only string,
  or ADF that converts to empty Markdown. A missing value is rendered as the literal
  `Not Available` (A-4).
- Single-line values (summary, title, status, description and branch) have their newlines
  replaced with spaces, and they pass through `Protect-DocSyncMarker`.
- **Valid existing DocSync document (Q-001)**, applied after reading the bytes. All conditions
  must hold:
  1. The bytes decode as strict UTF-8 (`UTF8Encoding($false, $true)`, VERIFIED E22; a leading
     BOM is tolerated), the file is readable, and it isn't empty.
  2. Line endings are normalized to LF before parsing; CRLF is accepted because of git
     `core.autocrlf`. The first line is exactly, and **case-sensitively** (`-ceq`),
     `<!-- docsync:document v1 -->`.
  3. Each of `<!-- docsync:section github:begin -->`, `...:end -->`, and likewise for `jira` and
     `confluence`, occurs **exactly once**, as a whole line matched case-sensitively (`-ceq`), in
     the order github begin, github end, jira begin, jira end, confluence begin, confluence end.
  4. No other line matches `(?i)^<!--\s*docsync:`. Detection is **case-insensitive** and
     whitespace-tolerant (DR-6). A mixed-case look-alike such as `<!-- DOCSYNC:section jira:end -->`
     therefore makes the document invalid rather than being taken as a marker. Because
     `Protect-DocSyncMarker` uses the same pattern, DocSync's own output can never contain such
     a line.
  5. Each section body (the lines strictly between its begin and end markers) is non-empty after
     trimming.

  Text outside the sections is ignored and is regenerated on the next write. Section bodies are
  carried forward **verbatim** for failed sources (AC-012). Duplicate sections can't arise:
  the builder writes each marker once, and the parser rejects duplicates.

### C8 Sync engine
- `Invoke-DocSync -ConfigPath <string>` returns
  `@{ Outcome; Sources=<ordered github,jira,confluence => @{Status; FailureCategory}>; ErrorFields; OutputUpdated }`.
  It writes nothing to stdout.
- `Read-ExistingOutput -Path` returns `@{ State='absent'|'valid'|'invalid'; Bytes; Sections }`.
- `Merge-DocSyncSections -Results -Existing` returns an ordered set of bodies. It is pure and
  implements step 5 of the run.
- `Write-DocSyncFileSafely -Path -Bytes -ExpectedBytes <byte[] or $null>` returns
  `@{ Written=<bool>; Reason=<'target_changed'|'write_error'|$null> }`.
  `ExpectedBytes` is `Existing.Bytes`, or `$null` when the target was absent at the pre-check.
  1. **Guard re-check (DR-7).** Immediately before writing, it re-reads the target.
     - If `ExpectedBytes` is `$null`, the target must still be absent.
     - Otherwise its current bytes must equal `ExpectedBytes`.
     - If the check fails, it doesn't write and returns `Reason='target_changed'`. That leads to
       outcome `output_write_failed` and exit 2 (DC-5, extended), with a stderr diagnostic.
  2. It writes the temp file `<dir>\.<name>.<random>.tmp` in the **same directory**, using
     `WriteAllBytes`. The `*.tmp` pattern is already in `.gitignore`.
  3. **Existing target:** `[IO.File]::Replace($tmp, $target, [NullString]::Value)` (DR-1).
     - Passing `$null` as the backup argument is forbidden: PowerShell converts it to `""`, and
       `Replace` then throws "The path is not of a legal form" (VERIFIED E13). `[NullString]::Value`
       works (VERIFIED E14).
     - **Absent target:** `[IO.File]::Move($tmp, $target)`. If a file has appeared since the
       re-check, `Move` throws and leaves that file unchanged (VERIFIED E16).
  4. **On any exception:**
     - If the target still exists, it deletes the temp file (best effort) and returns
       `Reason='write_error'`. The original is untouched in the verified cases (read-only
       target, E15; Move collision, E16).
     - If the target no longer exists, it **keeps** the temp file, because that file then holds
       the only copy of the content, and the stderr diagnostic gives the temp file name. See
       the limitations below.
  - It is never called when the outcome is `config_invalid`, `output_refused` or `failed`.
- **Limitations of the safe-replace safeguard (DR-7; stated accurately, not mitigated further).**
  - **Remaining race window.** The guard re-check narrows the race between the pre-check and the
    write, but doesn't remove it. Another process can still change or replace the target in the
    short window between the re-check and `Replace`, and that file would be overwritten. DocSync
    uses no file locking. Running it concurrently against the same output file, or editing the
    file while it runs, is unsupported (A-2: single manual run).
  - **Atomicity isn't guaranteed.** `Replace` relies on the Win32 `ReplaceFile` operation.
    Atomicity is not guaranteed by documentation and has not been verified locally. Per the
    vendor documentation, which is Unverified (assumption), when no backup file is given a rare
    failure can leave the original renamed or removed while the temp file survives under its
    own name. Step 4 keeps the temp file in that case so the content isn't lost. Manual recovery
    (renaming the temp file) is then needed.
  - **File system limits.** `Replace` requires the temp file and the target to be on the same
    volume, which holds because the temp file is in the same directory. It may be unsupported on
    some network or non-NTFS file systems; such runs end as `output_write_failed`.
  - **Attributes.** `Replace` carries the original file's attributes and ACL over to the
    replacement. A read-only target can't be replaced (E15) and ends as `output_write_failed`.
  - **Manual edits.** DocSync owns the whole file. Edits inside a source's section are silently
    replaced the next time that source succeeds. Text outside the markers is discarded on every
    write. This is documented for the README.

### C9 Summary & output
- `Get-DocSyncExitCode -Outcome` maps the outcome to an exit code:

| Outcome | Exit |
|---|---|
| `success` | 0 |
| `partial` | 1 |
| `failed` | 2 |
| `config_invalid` | 3 |
| `output_refused` | 3 (DC-1) |
| `output_write_failed` | 2 (DC-5, including the DR-7 target-changed case) |
| `unexpected_error` | 2 (DC-5) |

- `ConvertTo-DocSyncSummaryJson -Result` uses `ConvertTo-Json -Depth 5 -Compress` (VERIFIED E21).
  The default depth of 2 would stringify nested objects, so `-Depth 5` is set explicitly. Keys
  come from `[ordered]` dictionaries. Every value is an ASCII enum, a boolean, an integer, a
  fixed field name or `null`, so the console encoding can't change the bytes. Schema:
```json
{"outcome":"partial","exitCode":1,
 "sources":{"github":{"status":"unsuccessful","failureCategory":"rate_limited"},
            "jira":{"status":"unsuccessful","failureCategory":"authentication_failed"},
            "confluence":{"status":"successful","failureCategory":null}},
 "errorFields":[],"outputUpdated":true}
```
  - The `status` values are `successful`, `unsuccessful` and `not_attempted`, matching the
    AC-015 wording.
  - `failureCategory` is `null`, or one of the nine C2 categories: `missing_credential`,
    `rate_limited`, `authentication_failed`, `not_found`, `timeout`, `network_error`,
    `api_error`, `invalid_response` and `unexpected_error`.
  - `errorFields` lists the names of configuration keys that failed validation (for example
    `"timeout"`), never their values.
- `Write-DocSyncStdout -Text` calls `[Console]::Out.WriteLine` and is the only stdout writer.
  `Write-DocSyncDiagnostic -Message` calls `[Console]::Error.WriteLine("DocSync: " + message)`
  and is the only stderr writer. Messages come from fixed templates, for example:
  - `"jira: authentication_failed (HTTP 401)"`
  - `"github: rate_limited (HTTP 429)"`
  - `"github: api_error (redirect not followed or request not completed)"`
  - `"output: target changed since pre-check; not written"`
  - `"config: invalid field 'timeout'"`

### C10 CLI
- `src/Sync-Documentation.ps1` takes `param([string]$ConfigPath)`. It is deliberately **not**
  `Mandatory`, because PS 5.1 would otherwise prompt interactively. The script imports
  `$PSScriptRoot\DocSync\DocSync.psm1` and runs `exit (Invoke-DocSyncCli -ConfigPath $ConfigPath)`.
- `Invoke-DocSyncCli` treats an empty `ConfigPath` as `config_invalid`. It wraps `Invoke-DocSync`
  in a top-level `try/catch`; a caught exception becomes `unexpected_error`, the sources keep
  whatever state they reached, and a summary is still emitted. It writes the summary exactly
  once and returns the exit code. Internal calls assign or `[void]` their results, so nothing
  else reaches the pipeline.
- **Documented usage (DR-3).**
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 -ConfigPath docsync.config.json`
  - `-ExecutionPolicy Bypass` is **required** on this machine (E4, E5). It applies only to that
    `powershell.exe` process. No step uses `Set-ExecutionPolicy`, and the machine and user
    policies are left unchanged.
  - The process-scoped bypass doesn't override an execution policy set by Group Policy
    (MachinePolicy or UserPolicy scope). Those scopes are `Undefined` here (E4). Where Group
    Policy enforces a policy, DocSync can't be launched this way, and that is out of scope.
- **Launch failures aren't DocSync results.** If the host refuses to run the script, for example
  because of execution policy, `powershell.exe` exits 1 with **empty stdout** (E5). That exit
  code collides with "partial success" (Q-017) but comes from the host, not from DocSync, so the
  approved exit codes are unchanged. The README states that a non-zero exit with no JSON on
  stdout is a launch failure. The process tests assert that stdout is non-empty JSON, so they
  catch it.
- The script runs once and exits. It has no scheduling or background mode (AC-D2).

## Error Handling Strategy
- **Configuration errors** stop the run before any HTTP request or output I/O. The summary marks
  every source `not_attempted`, and the exit code is 3 (Q-016, Q-017, AC-D6).
- **Output-path pre-check.** A file at the output path that isn't a valid DocSync document
  (including an empty or unreadable file) is refused before retrieval. The file stays
  byte-for-byte unchanged, a stderr diagnostic is written, and the exit code is 3 (DC-1, DC-6).
- **Per-source isolation.** Each source runs inside its own `try/catch`. Any failure becomes one
  sanitized category, and the other sources always run (Q-016, AC-003, AC-D11).
  - A README 404 is the only non-2xx response treated as a missing optional field (DC-7).
- **Rate limiting** gives the category `rate_limited`. It is a source failure like any other,
  with no retry and no waiting on `Retry-After` (DR-2).
- **Refused redirects** give the category `api_error`, with the fixed diagnostic "redirect not
  followed or request not completed" (DR-5).
- **Missing optional fields** are rendered as `Not Available` and are not failures (Q-004,
  AC-002).
- **Timeouts.** `-TimeoutSec` is applied to every request. A timeout gives the category
  `timeout`. There are no retries (Q-005).
- **All sources failed.** No write happens, the output is unchanged or absent, and the exit code
  is 2 (AC-004, A-1).
- **Target changed since the pre-check, or write failure.** Nothing is written, or the temp file
  is removed while the original stays intact. The outcome is `output_write_failed` and the exit
  code is 2 (DC-5). See the C8 limitations for the rare case where the temp file is kept.
- **Unexpected internal error.** A summary is still emitted, the outcome is `unexpected_error`
  and the exit code is 2 (DC-5).
- **Channels.** stdout carries only the summary. Diagnostics go only to stderr. There is no log
  file (AC-D1).

## Security Considerations
- **Credentials come from environment variables only** (NFR-001, Q-007, C-2). One set of
  variables per source, so a missing variable fails only that source (Q-016):

| Source | Variables | Auth |
|---|---|---|
| GitHub | `DOCSYNC_GITHUB_TOKEN` | `Bearer` |
| Jira | `DOCSYNC_JIRA_EMAIL`, `DOCSYNC_JIRA_API_TOKEN` | Basic `email:token` |
| Confluence | `DOCSYNC_CONFLUENCE_EMAIL`, `DOCSYNC_CONFLUENCE_API_TOKEN` | Basic `email:token` |

  If either Jira variable, or either Confluence variable, is missing or empty, that source fails
  with `missing_credential`. The Jira and Confluence variables may hold the same values when one
  Atlassian account is used for both.
- **Minimum read-only scopes (G-1).** These are operator responsibilities. **Every scope name and
  gateway URL below is Unverified (assumption)** and must be confirmed at Review or Verification
  against the vendors' current documentation.
  - **GitHub:** a fine-grained personal access token restricted to the single configured
    repository, with **Metadata: Read-only** (mandatory) and **Contents: Read-only** (README).
    No other permissions.
  - **Jira:** preferably a *scoped* Atlassian API token with read-only scope only (classic
    `read:jira-work`). Scoped tokens are called through the API gateway, so `jiraBaseUrl` is set
    to `https://api.atlassian.com/ex/jira/<cloudId>`. The client appends `/rest/api/3/...`
    unchanged. With an unscoped classic token, use an account that has only *Browse* permission
    on the project.
  - **Confluence:** a scoped token with read-only page scope (granular `read:page:confluence`),
    with `confluenceBaseUrl` set to `https://api.atlassian.com/ex/confluence/<cloudId>`. The
    client appends `/wiki/api/v2/...`. With an unscoped classic token, use an account that has
    only *View* permission on the space.
- **Read-only access to sources (C-4).** C2 exposes only `GET`. No client builds a write request.
  A unit test asserts that `-Method Get` is used on every call.
- **No leakage (AC-008, AC-015, AC-D1).**
  - Credentials live only in local variables inside a client and in the header hashtable passed
    to C2.
  - They are never stored in records or results, and never interpolated into diagnostics.
  - Failure information is reduced to the fixed category enum. Rate-limit header values are
    compared, never emitted.
  - `-MaximumRedirection 0` prevents headers from being forwarded to another host (VERIFIED E12).
  - The `https`-only base URLs (DC-8) mean Basic credentials are never sent in clear text.
  - URLs with user-info are rejected, so a credential can't be embedded in the configuration.
- **Tests use sentinel secrets.** Values such as `SENTINEL-GH-7f3a` are placed in the
  environment, and tests assert that they are absent from stdout, stderr, the generated file and
  the temp directory. The example configuration is tested for the absence of keys matching
  `token|password|secret|apikey|credential|auth` and of values that look like credentials (AC-D4).
- **Committed files: what the existing secret-scan hook does and does not cover (DR-8).**
  - The scan in `.claude/hooks/check-staged-secrets.sh` is a **Claude Code `PreToolUse` hook**
    (`.claude/settings.json`). It is **not a git pre-commit hook**: no git hook is installed and
    `core.hooksPath` is unset (VERIFIED E24).
  - It only inspects **Bash and PowerShell tool calls made by Claude Code** whose command
    contains a `git … commit`.
  - It does **not** cover:
    - commits made by a human in a terminal, an IDE or a git GUI
    - **GitHub MCP file-write or commit tools**, which create commits through the GitHub API
      without a local `git commit`
    - commits by any other tool, agent or automation outside Claude Code's Bash/PowerShell tools
    - sessions where Claude Code can't launch the hook, for example without Git Bash (see the
      README limitations)

    It is also pattern-based, so it can miss secrets.
  - The hook is therefore one safeguard, not a guarantee for AC-008.
  - Additional controls:
    - the `.gitignore` entries (`.env*`, `*.tmp`)
    - the credential-free example config test (AC-D4)
    - **Verification (stage 7) also scans the full diff** for the test sentinel values and the
      credential patterns before the PR is created
    - human review of the diff at the commit and PR approval gates
- **Content as data.** Source content can't forge markers (`Protect-DocSyncMarker`, which is
  case-insensitive) and is never executed. There is no `Invoke-Expression`, and none of the
  PS 5.1 HTML DOM parsing.

## Testing Strategy
- **Runner (DR-3).** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`.
  The process-scoped bypass is required: without it, Pester 5.7.1 fails to import (E5).
  `Run-Tests.ps1` pins Pester 5.7.1 (see Technology Choices) and runs `tests/unit` and
  `tests/integration` with `Run.Exit = $true`. `Set-ExecutionPolicy` is never used.
- **No network (AC-D5).** `TestHelpers.ps1` installs a network guard in every file:
  `Mock Invoke-WebRequest -ModuleName DocSync { throw 'network disabled in tests' }` and the same
  for `Invoke-RestMethod`.
  - Client and integration tests mock `Invoke-DocSyncHttp -ModuleName DocSync`, returning fixture
    objects or failure results.
  - C2's own tests mock `Invoke-WebRequest`. They construct a
    `[System.Net.WebException]::new('x',[System.Net.WebExceptionStatus]::Timeout)` for the
    timeout case and an `[InvalidOperationException]` for the refused redirect. Status-code and
    rate-limit classification are tested through the pure `Get-DocSyncFailureCategory`. The
    header-to-`IsRateLimited` derivation is tested in a small pure helper that receives a
    headers dictionary.
- **Fixtures.** Fixture JSON follows the *assumed* vendor shapes listed above. Passing tests
  prove behaviour against those assumptions, not against the live APIs. Golden files are stored
  with LF and protected by the documented `.gitattributes` change `tests/fixtures/** -text`
  (DR-4).
- **Determinism.** Tests use no clock, no randomness in assertions and no ordering assumptions
  about the file system. Files go under `$TestDrive`, using the real path for .NET calls.
  Environment variables are saved and restored around each test, and the suite gives the same
  results on every run.

| Level | File | Scope | ACs |
|---|---|---|---|
| Unit | `Config.Tests.ps1` | Each mandatory key missing or invalid. Timeout absent gives 30; 1 and 300 accepted; 0, 301, 2.5, `"30"`, `true` and `null` rejected. Bad JSON, missing file, https/user-info rules, relative path resolution. Example config is valid and credential-free. Credential lookup treats empty/whitespace as missing. | AC-013, AC-D4, AC-D6, AC-D11 |
| Unit | `Http.Tests.ps1` | Category mapping for 401, 403 (no rate-limit headers), 404, 500 and other 4xx; **429 gives `rate_limited`; 403 with `X-RateLimit-Remaining: 0` gives `rate_limited`; 403 with `Retry-After` gives `rate_limited`** (DR-2); timeout and network errors; **a mocked `InvalidOperationException` gives `api_error` with detail `redirect_not_followed` and a null status code** (DR-5). Non-JSON gives `invalid_response`. UTF-8 decoding of non-ASCII bytes. `-Method Get`, `-TimeoutSec` and `-MaximumRedirection 0` passed through. Header values never appear in the result. | AC-003, AC-015, NFR-003, C-4, C-5 |
| Unit | `GitHubClient.Tests.ps1` | Full record. Null description/branch. README 404 gives Not Available. README 500 is a source failure. Bad base64 gives `invalid_response`. Missing token makes no request. Headers are not in the result. | AC-009, AC-002, AC-003, AC-D11 |
| Unit | `JiraClient.Tests.ps1` | Full record. `fields` query includes the configured AC field. Missing summary or status gives `invalid_response`. Description absent. Missing email or token. | AC-014, AC-003, AC-D11 |
| Unit | `ConfluenceClient.Tests.ps1` | Title and body. Body absent gives Not Available. Missing title, or an unparseable body string, gives `invalid_response`. Missing credential. | AC-010, AC-002, AC-003, AC-D11 |
| Unit | `MarkdownConverter.Tests.ps1` | Every row of the ADF mapping table. Omission flag. Table rendering. Fence lengthening. Heading offset and cap. README demotion outside fences. Normalization rules. Marker neutralization, **including mixed-case and extra-space variants (`<!-- DOCSYNC:section jira:end -->`, `<!--  DocSync:`)** (DR-6). Labelled section: heading label, bold label (a KAN-4-shaped fixture), **colon outside the bold (`**Acceptance criteria**:`)** (DR-9), case and colon variants, end rules, no label. | AC-D9, AC-D10, AC-D3 |
| Unit | `DocumentBuilder.Tests.ps1` | Each section body. `Not Available` and `Source unavailable` literals. Omission note present only when needed. Full document matches the golden file byte for byte. Rendering twice gives identical bytes. No timestamps or summary values. Q-015 precedence (field wins, empty field falls back, neither gives Not Available, non-text field type). Parser: valid, CRLF valid, BOM tolerated, placeholder doc valid; missing, duplicated or out-of-order section, unknown marker, **mixed-case look-alike marker line (invalid)** (DR-6), missing header, empty file and invalid UTF-8 are all invalid. Source content containing a mixed-case forged marker yields a document that parses as valid. | AC-001, AC-002, AC-005, AC-D3, AC-D10, AC-012 (placeholder), Q-001 |
| Unit | `SyncEngine.Tests.ps1` | Merge table (success / fail+existing / fail+none). All-failed means no write and no file created. Identical bytes means no write. **Real (unmocked) `Replace` over an existing file in `TestDrive`: new bytes present, temp file gone** (DR-1). **Guard: target modified after the pre-check gives no write, `target_changed`, original bytes intact; target created after an "absent" pre-check gives no write** (DR-7). Read-only target gives `write_error`, original intact, temp removed. Refusal path makes no client calls. | AC-004, AC-005, AC-006, AC-012, AC-D7, AC-D8, A-1 |
| Unit | `Output.Tests.ps1` | Outcome-to-exit-code mapping. Summary schema, key order and depth (nested objects are not stringified). `rate_limited` serialized as a plain category. `not_attempted` for config_invalid and output_refused. stdout writer is used exactly once. | AC-015, AC-D1, AC-D6, AC-D7 |
| Integration | `Sync.Integration.Tests.ps1` | `Invoke-DocSyncCli` end to end, with mocked `Invoke-DocSyncHttp` and stdout/stderr captured through `[Console]::SetOut/SetError` into `StringWriter`s. Scenarios: (1) all succeed: three sections, exit 0, golden match; (2) missing optional fields; (3) each failure category per source, **including `rate_limited`**, giving partial results and exit 1; (4) all fail with an existing valid doc: file hash unchanged, exit 2; all fail with no doc: no file created; (5) repeat run with unchanged data: byte-identical, no duplicate markers, `outputUpdated=false`; (6) changed source data over an **existing** file (real replace): only that section changes, exit 0; (7) partial run over an existing doc: failed section kept verbatim, otherwise placeholder, exit 1; (8) non-DocSync file: byte-identical, exit 3, zero HTTP calls; (9) one missing credential: other sources still attempted; (10) sentinel credentials absent from stdout, stderr and the file; (11) stdout holds exactly one JSON document, **and after the run the output directory and the config directory contain only the expected files: no `*.log` file and no leftover `*.tmp` file** (DR-10). | AC-001 to AC-006, AC-008, AC-012, AC-015, AC-D1, AC-D3, AC-D7, AC-D8, AC-D11 |
| Integration (process) | `Cli.Process.Tests.ps1` | Starts a real `powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 ...` (the **Bypass argument is mandatory** in the child arguments, DR-3), with stdout and stderr redirected. Each case asserts that stdout is non-empty and parses as exactly one JSON document, which rules out a launch failure being mistaken for a result. Covers only cases that make no HTTP request: invalid config gives exit 3; no `-ConfigPath` gives exit 3 with no prompt; refusal gives exit 3 with the file unchanged; all credential variables cleared gives exit 2, all `missing_credential`, and no network use. | AC-D1, AC-D2, AC-D6, AC-D7, AC-D8, AC-D11 |
| Review / Verification (manual) | — | Read-only token scopes and all Unverified (assumption) vendor details (G-1); stage-7 scan of the full diff for sentinel values and credential patterns (DR-8); component separation. | NFR-001 / G-1, AC-008, AC-011 |

**AC-007 / AC-D5 coverage check.** The suite covers:
- From AC-007: success (integration 1), missing fields (2), API failures (3), repeated
  synchronization (5) and changed content (6).
- From AC-D5: config validation (`Config.Tests.ps1`), all-fail (4), partial (3, 7), summary
  contents (`Output.Tests.ps1` and 11), exit codes (`Output.Tests.ps1` and process tests),
  refusal (8), fidelity rules (`MarkdownConverter.Tests.ps1`), AC-field precedence
  (`DocumentBuilder.Tests.ps1`), missing credential (9) and credential absence (10).

AC-011 is shown by the unit suites themselves: each component is tested in isolation, the
builder and converter without any HTTP mock, and the clients without any file system.

## Decisions on Stage-1 Open Items

1. **AC-D8 order and exit code (Notes a).** The check runs **before** any source retrieval,
   right after configuration validation.
   - It means no credentials are sent and no API calls are made for a run that can't write.
     It also keeps the guarantee simple: the file is never touched.
   - The refusal reuses **exit code 3**, with outcome `output_refused`, all sources
     `not_attempted`, and a stderr diagnostic.
   - Justification: the configured `outputPath` points at a file DocSync must not write, so this
     is a pre-flight failure of the run's inputs. It has exactly the Q-016 shape (nothing
     attempted, nothing modified). Codes 0, 1 and 2 describe source outcomes and would be
     misleading here, and **no new code is added** (DC-1, accepted in revision 1).
   - Revision 2 adds the write-time guard (DR-7), which protects AC-D8 against a file swapped in
     after the pre-check. See C8.
2. **AC-D10 label recognition (Notes b).** The rule is in C6 "AC-D10 label rule". A heading
   **or** a fully bold paragraph whose text, case-insensitive with whitespace normalized and an
   optional trailing colon removed, equals "acceptance criteria" is recognized. The first match
   wins, and the end-of-section rules are defined. Revision 2 also ignores whitespace-only and
   colon-only text nodes in the bold test (DR-9) (DC-2).
3. **AC-D9 rich content in Jira (Notes c).** Jira descriptions go through the same ADF converter
   as Confluence, so mentions and images/media in Jira are **dropped**, and the same fixed
   omission note is added to the Jira section. The GitHub README passes through unchanged apart
   from normalization, heading demotion and marker neutralization; images in it are kept (DC-3).
4. **AC-D6 non-integer timeout (Notes d).** Rejected with a validation failure (exit 3), because
   `Invoke-WebRequest -TimeoutSec` accepts only whole seconds (DC-4).
5. **G-1 credentials.** The variable names and minimum read-only scopes are listed under Security
   Considerations. The scope names and gateway URLs are Unverified (assumption).
6. **Q-001 recognition and AC-012 preservation.** A fixed first-line document marker plus exactly
   one begin/end marker pair per source, in fixed order, with no unknown markers (detected
   case-insensitively) and non-empty bodies. Failed sources keep their previous body verbatim.
   If there is no valid prior document, the body is the `Source unavailable` placeholder. Source
   text is neutralized, case-insensitively, so it can't forge markers. See C6 and C7.
7. **API representation.** Jira REST v3 `description` (ADF) and Confluence REST v2
   `body-format=atlas_doc_format` (ADF), both Unverified (assumption). One converter serves both.
   The rejected options and the reasons are in Technology Choices.
8. **Safe file update.**
   1. Re-check the target right before writing.
   2. Write a temp file in the same directory.
   3. Replace with `[IO.File]::Replace($tmp, $target, [NullString]::Value)` (DR-1), or `Move`
      when the target is absent.

   The write is skipped when the bytes are identical, and never happens after a config failure,
   a refusal or an all-failed run. The limitations are stated in C8.

## Decisions Requiring Human Confirmation
DC-1 to DC-10 were accepted with revision 1. They are kept, with their IDs unchanged. Revision 2
**alters two of them**, and both changes are marked below. The human approved the DR-1 to DR-10
corrections, but the altered DCs should be re-confirmed when the revision is approved.

| ID | Decision | Proposed | Alternative | Revision 2 change |
|---|---|---|---|---|
| DC-1 | Refusing a non-DocSync output file (AC-D8) | Checked before retrieval. **Reuse exit 3**; outcome `output_refused`; all sources `not_attempted`. | Check after retrieval and exit 2. | Unchanged. DR-7 adds a write-time guard whose failure falls under DC-5, not DC-1. |
| DC-2 | "Acceptance criteria" heading match (AC-D10, Q-015) | Case-insensitive match, optional trailing colon. Any heading level **or a fully bold paragraph** counts as the label. First match wins. **Whitespace-only and colon-only text nodes are ignored in the "fully bold" test.** End rules as defined in C6. | Headings only. | **Altered (DR-9):** it now also recognizes `**Acceptance criteria**:`. Strictly a widening; every label recognized before is still recognized. |
| DC-3 | Jira mentions and images (AC-D9) | Dropped, with the same fixed omission note as Confluence. The GitHub README passes through unchanged. | Keep the mention display text in Jira. | Unchanged. |
| DC-4 | Non-integer timeout (AC-D6) | Reject, giving exit 3. | Accept and round up. | Unchanged. |
| DC-5 | Run failures that aren't source failures, after validation | Exit **2**, with outcome `output_write_failed` or `unexpected_error`. The original file is intact. **The target changing between the pre-check and the write also counts as `output_write_failed`.** In the rare Replace partial failure, the temp file is kept rather than deleted. | Exit 3, or a new code (rejected). | **Altered (DR-7):** a new trigger (target changed) and the temp-retention rule. The exit code and outcome name are unchanged. |
| DC-6 | An empty or unreadable file at the output path | Refused (DC-1). | Treat a 0-byte file as absent. | Unchanged. |
| DC-7 | README returns 404 | `Not Available`. Any other README failure is a GitHub source failure. | Treat it as a source failure. | Unchanged. A README 429 or rate-limited 403 is now reported as `rate_limited` (DR-2). |
| DC-8 | Validation details | `https`-only base URLs with no user-info. `outputPath` relative to the config file. The parent directory must exist. Unknown keys are ignored with a warning. The ID formats are as in C1. | Relative to the current directory, and similar alternatives. | Unchanged. |
| DC-9 | Type of the Jira acceptance-criteria field value | A string or an ADF document is used. Any other type counts as empty. | Generic string conversion. | Unchanged. |
| DC-10 | Which ADF nodes count as "macros" | Extension nodes plus `status`, `date` and `placeholder`, and unknown nodes, are dropped with the note. Container nodes keep their child content. | Also drop panels and expands. | Unchanged. The node names are now explicitly marked Unverified (assumption). |

## Risks & Trade-offs
| Risk / trade-off | Impact | Mitigation |
|---|---|---|
| The vendor endpoint shapes, ADF node names, scope names and gateway URL forms are Unverified (assumption) | Fixtures may not match the live APIs; the operator may mis-provision tokens | Listed explicitly in "Verified Facts and Unverified Assumptions". Must be confirmed at Review or Verification, or by an operator's live read-only call. The base URLs are opaque prefixes, so both the site and gateway forms work without code changes. |
| Execution policy is Restricted on the target machine (E4) | Without the bypass, a launch fails with exit 1 and empty stdout, which looks like "partial" | `-ExecutionPolicy Bypass` (process-scoped) in every documented command and in the process tests; README note on empty stdout. Group Policy-enforced policies can't be bypassed this way and are out of scope. |
| `core.autocrlf=true` (E24): golden files get CRLF on checkout | Byte-exact tests fail on a fresh clone | The documented implementation task `tests/fixtures/** -text` in `.gitattributes` (DR-4). |
| `core.autocrlf=true`: a committed generated `.md` may be checked out with CRLF | The next run rewrites it with LF; git shows no diff after normalization | The parser accepts CRLF. An optional `eol=lf` entry for the example output needs separate approval. |
| The safe-replace safeguard has a race window, no guaranteed atomicity, and a rare partial-failure state | A concurrent change could be overwritten; rarely, manual recovery from the temp file is needed | The guard re-check (DR-7) narrows the race. The temp file is kept when the target disappears. Limitations documented in C8 and the README. Concurrent runs are unsupported. |
| The secret-scan hook covers only Claude Code Bash/PowerShell commit commands | Secrets committed through other paths aren't caught | Stated precisely under Security (DR-8). Additional controls: the stage-7 diff scan, `.gitignore`, the example-config test and human review. |
| A bold-label heuristic can end a section early if the AC content itself contains a bold paragraph ending in `:` | AC section truncated | A deterministic, documented rule (DC-2). The configured field (Q-015) is the precise path. |
| ADF loss: dropped unknown nodes, flattened table cells, demoted heading levels capped at 6 | Reduced fidelity | Within Q-019. The omission note signals the loss. Golden tests pin the behaviour. |
| PS 5.1 `ConvertFrom-Json` fails on keys that differ only in case and on nesting over about 100 levels (VERIFIED E18, E19) | A source response may be rejected | Mapped to `invalid_response` (source failure, not a crash). Payloads here are small. |
| `-TimeoutSec` in PS 5.1 doesn't bound DNS resolution precisely | Real wall-clock time may exceed the timeout slightly | Acceptable for a manual tool. Documented. |
| Rate-limit detection relies on headers the vendors are assumed to send (Unverified (assumption)) | A throttled 403 without those headers is still reported as `authentication_failed` | The diagnostic includes the HTTP status. 429 is always `rate_limited`. |
| `-MaximumRedirection 0`: a renamed GitHub repository (301) fails. PS 5.1 surfaces this as `InvalidOperationException` with no status code (E12). | The category is `api_error`, and the diagnostic can't show the 3xx status; it says "redirect not followed or request not completed" | Safer than forwarding credentials. The user updates the config. |
| Text outside markers, and manual edits inside sections, are discarded on rewrite | Manual edits are lost | DocSync owns the whole file. Documented in C8 and the README (DR-7). |
| Source text isn't Markdown-escaped | Stray `*` or `_` may render as emphasis | Deterministic either way. This avoids a complex escaper. |

## Requirements Traceability

| Requirement / AC | Components | Test level |
|---|---|---|
| FR-001 Configuration | C1, C10 | Unit (Config), Process |
| FR-002 GitHub retrieval | C3, C2 | Unit (GitHubClient), Integration |
| FR-003 Jira retrieval | C4, C2, C7 (precedence), C6 (labelled section) | Unit (JiraClient, DocumentBuilder, Converter), Integration |
| FR-004 Confluence retrieval | C5, C2 | Unit (ConfluenceClient), Integration |
| FR-005 Consolidated Markdown | C6, C7 | Unit (Converter, DocumentBuilder), Integration |
| FR-006 Repeatable sync | C7 (markers, parser), C8 (merge, guarded replace, idempotent write) | Unit (DocumentBuilder, SyncEngine with real replace), Integration |
| FR-007 Graceful failure | C2 (categories including `rate_limited`), C3/C4/C5, C8 (isolation, all-failed rule) | Unit, Integration |
| FR-008 Summary | C9, C10 | Unit (Output), Integration, Process |
| NFR-001 Credentials | C1 (env lookup), C2, C3/C4/C5 (header scope), C9 (sanitized output) | Integration (sentinels), Unit (example config), Review/Verification (G-1, diff scan) |
| NFR-002 Maintainability | Component split C1 to C10 | Review, unit suites per component |
| NFR-003 Testability | C2 seam, pure C6/C7 | All suites (network guard, process-scoped Bypass runner) |
| NFR-004 Determinism | C6 (normalize), C7 (fixed format), C8 (byte compare) | Unit (golden, `-text` fixtures), Integration (repeat) |
| AC-001 | C3, C4, C5, C7, C8 | Integration 1, Unit (DocumentBuilder) |
| AC-002 | C3, C4, C5, C7 | Unit (clients, builder), Integration 2 |
| AC-003 | C2, C3, C4, C5, C8, C9 | Unit (Http, clients), Integration 3 |
| AC-004 | C8, C9 | Unit (SyncEngine), Integration 4 |
| AC-005 | C7, C8 | Unit (builder, engine), Integration 5 |
| AC-006 | C7, C8 | Unit (SyncEngine real replace), Integration 6 |
| AC-007 | Test suite | See AC-007 / AC-D5 coverage check |
| AC-008 | C1, C2, C3/C4/C5, C9 | Integration 10, Unit (example config), Verification diff scan, Review |
| AC-009 | C3 | Unit (GitHubClient), Integration 1 |
| AC-010 | C5 | Unit (ConfluenceClient), Integration 1 |
| AC-011 | Component split | Unit suites run in isolation, Review |
| AC-012 | C7, C8, C9 | Unit (SyncEngine merge and real replace), Integration 3, 7 |
| AC-013 | C1 | Unit (Config), Process |
| AC-014 | C4, C7 | Unit (JiraClient, DocumentBuilder), Integration 1, 2 |
| AC-015 | C9, C2 (category set) | Unit (Output, Http), Integration 11 |
| AC-D1 | C9, C10 | Integration 11 (including the no-log/no-tmp assertion), Process |
| AC-D2 | C10 | Process |
| AC-D3 | C6, C7 | Unit (golden, double render), Integration 5 |
| AC-D4 | C1, example config | Unit (Config) |
| AC-D5 | Test infrastructure | All suites (network guard, determinism rules, `-text` fixtures) |
| AC-D6 | C1, C8, C9 | Unit (Config, Output), Process |
| AC-D7 | C9, C8 | Unit (Output, SyncEngine), Integration, Process |
| AC-D8 | C7 (validity), C8 (pre-check and write-time guard) | Unit (SyncEngine), Integration 8, Process |
| AC-D9 | C6, C7 (note) | Unit (Converter, DocumentBuilder) |
| AC-D10 | C6, C7 | Unit (Converter, DocumentBuilder) |
| AC-D11 | C1, C3/C4/C5, C8 | Unit (clients), Integration 9, Process |
| C-1 to C-7, A-1 to A-8 | C-4: C2 GET-only. C-5: C1/C2. C-7: C9/C10. A-1: C8. A-2: C8 (no concurrency support). A-3, A-4, A-8: C7. A-5: C7 parser. A-7: C1/clients. | As above |

All approved requirement and acceptance-criterion IDs (FR-001 to FR-008, NFR-001 to NFR-004,
AC-001 to AC-015, AC-D1 to AC-D11) are unchanged. requirements.md wasn't modified.

## Revision History
| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-30 | First version, from the approved requirements.md (hash 0fcca0c9). Approved with DC-1 to DC-10 (hash be580f4…), then invalidated by design review cycle 1. |
| 2 | 2026-11-30 | Consolidated revision for design-review.md cycle 1 (hash 47f070a…, FAIL), as approved by the human: "Revise with DR-1 through DR-10." The mapping is below. |

| Finding | Severity | Resolution | Sections changed |
|---|---|---|---|
| DR-1 | BLOCKING | `Replace` now passes `[NullString]::Value` as the backup argument, and `$null` is explicitly forbidden (E13, E14). Added a real, unmocked replace test over an existing file. | C8 `Write-DocSyncFileSafely`; Decisions on Stage-1 Open Items item 8; Testing Strategy (`SyncEngine.Tests.ps1`, integration 6 and 7); Verified Facts |
| DR-2 | MAJOR | Added the sanitized category `rate_limited`, detected as 429, or as 403 with `X-RateLimit-Remaining: 0` or `Retry-After`. Header values are never emitted, and nothing is retried. Stated as being within AC-003, AC-015 and AC-D11, not a new requirement. | C2 contract and classification table; C9 summary schema and templates; Error Handling; Technology Choices (no retries); Testing (`Http.Tests.ps1`, `Output.Tests.ps1`, integration 3); Risks; DC-7 note |
| DR-3 | MAJOR | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File …` (process-scoped only, never `Set-ExecutionPolicy`) in the CLI usage, the test runner command and the process-test child arguments. Documented that exit 1 with empty stdout is a launch failure, and the Group Policy limitation. | Technology Choices; C10; Testing Strategy (runner, `Cli.Process.Tests.ps1`); Directory Structure (README task); Risks |
| DR-4 | MAJOR | Documented the implementation task of adding `tests/fixtures/** -text` to `.gitattributes`. The file isn't modified in this stage. Golden files must use LF. | Directory Structure ("Changes documented for implementation"); Testing Strategy (fixtures); Risks |
| DR-5 | MINOR | An `InvalidOperationException` from a refused 3xx maps to `api_error`, with the detail `redirect_not_followed`, a null status and an accurate diagnostic text. Added a mocked test. Corrected the risk text. | C2; C9 templates; Error Handling; Testing (`Http.Tests.ps1`); Risks |
| DR-6 | MINOR | Marker protection and rule-4 detection are case-insensitive and whitespace-tolerant, using the same pattern. Real markers are matched case-sensitively. Added mixed-case tests. | C6 `Protect-DocSyncMarker`; C7 validity rules 2 to 4; Testing (Converter, DocumentBuilder) |
| DR-7 | MINOR | Added a write-time guard: the target must still equal the pre-check bytes, or still be absent, otherwise `output_write_failed` and exit 2. Added the temp-retention rule for the rare Replace partial failure. Stated the safeguard's limitations accurately (race window, atomicity, file system, attributes, manual edits). README task. | Overview; Data Flow step 7; C8; C9 exit table; Error Handling; DC-5 (altered); Risks; Testing (`SyncEngine.Tests.ps1`) |
| DR-8 | MINOR | Corrected the hook description: it is a Claude Code `PreToolUse` hook that only covers Claude Code Bash/PowerShell commit commands. Not covered: human terminal, IDE or GUI commits, GitHub MCP file-write and commit tools, other tools, and sessions where the hook can't launch. Added the stage-7 diff scan. | Security Considerations; Testing (Review/Verification row); Traceability (AC-008, NFR-001); Risks |
| DR-9 | MINOR | The bold-label test ignores whitespace-only and colon-only text nodes, so `**Acceptance criteria**:` is recognized. Added a test. | C6 AC-D10 label rule; DC-2 (altered, widened); Decisions item 2; Testing (`MarkdownConverter.Tests.ps1`) |
| DR-10 | MINOR | Integration scenario 11 asserts that there is no `*.log` file and no leftover `*.tmp` file in the output and config directories. | Testing Strategy (integration table); Traceability (AC-D1) |
| Human item 9 | — | Added the "Verified Facts and Unverified Assumptions" section, with the design review's local checks cited as VERIFIED (E1 to E24) and every vendor endpoint, ADF, scope and gateway detail marked Unverified (assumption), with inline markers. | New section; Overview; Technology Choices; Source requests; C3–C6; Security; Risks |
