# Implementation Plan — KAN-4
Based on: architecture.md revision 2 (ee91ac9…), design-review.md cycle 2 PASS (b8fbb9d…), requirements.md (0fcca0c…), all approved.
File name: `implementation-plan.md` replaces the framework default `impl-plan.md` for this work item, at the human's request.

**Platform:** Windows PowerShell 5.1 with built-ins only. Tests use **Pester 5.7.1**, which is
already installed and pinned. Every command below uses
`powershell.exe -NoProfile -ExecutionPolicy Bypass …`; the bypass is process-scoped, and
`Set-ExecutionPolicy` is never used. "§" refers to a section of architecture.md, which stays the
source of truth for contracts. This plan does not restate it.

**Ownership:**
- T0: the orchestrator, after human approval.
- T1–T13: the developer-agent, at stage 5.
- Q1–Q12: the quality-agent, at stage 7.
- The developer-agent writes no Pester tests. It verifies each task with the ad-hoc checks in
  "Done when", which need no network and no real credentials.

## Files and Directory Structure
This follows architecture § Proposed Directory Structure.
```
.gitattributes                    (modified: + tests/fixtures/** -text)
README.md                         (modified: + DocSync usage section)
docsync.config.example.json
src/Sync-Documentation.ps1
src/DocSync/DocSync.psm1  Config.ps1  Http.ps1  GitHubClient.ps1  JiraClient.ps1
            ConfluenceClient.ps1  MarkdownConverter.ps1  DocumentBuilder.ps1
            SyncEngine.ps1  Output.ps1  Cli.ps1
tests/Run-Tests.ps1  TestHelpers.ps1
tests/unit/*.Tests.ps1  tests/integration/*.Tests.ps1
tests/fixtures/{github,jira,confluence,expected}/
docs/sdlc/KAN-4/implementation-summary.md   (stage-5 artifact)
```
All `.ps1` files must be ASCII-only.

## Implementation Tasks (dependency order)

| ID | Task | Files | Depends on | Covers (FR/AC) | Done when |
|---|---|---|---|---|---|
| T0 | **Branch setup (orchestrator only, after human approval; not the developer-agent).** Create `feature/KAN-4-docsync` from `feature/agentic-sdlc-framework`: `git switch -c feature/KAN-4-docsync feature/agentic-sdlc-framework`. The untracked `docs/sdlc/KAN-4/` artifacts carry over in the working tree. Committing them needs separate approval. | — | Human approval of this plan | — | `git branch --show-current` prints `feature/KAN-4-docsync`, and its base commit is the framework branch HEAD. |
| T1 | Add `tests/fixtures/** -text` to `.gitattributes` (DR-4), keeping the `*.sh` line. Create the directory skeleton and the empty component files. Write `DocSync.psm1`: dot-source C1–C10 in fixed order (Output, Config, Http, clients, MarkdownConverter, DocumentBuilder, SyncEngine, Cli) and export the public functions (§ Components). | `.gitattributes`, `src/DocSync/*.ps1` | T0 | NFR-002, AC-011, AC-D5 | `Import-Module .\src\DocSync\DocSync.psm1 -Force` loads without error under Bypass. `git check-attr text tests/fixtures/expected/x.md` reports `unset`. |
| T2 | **Output (C9):** `Write-DocSyncStdout` and `Write-DocSyncDiagnostic` are the only writers to stdout and stderr. `Get-DocSyncExitCode` uses the outcome table. `New-DocSyncSummary` and `ConvertTo-DocSyncSummaryJson` use `-Depth 5 -Compress` with ordered keys, and the 9-category enum includes `rate_limited` (§ C9). | `Output.ps1` | T1 | FR-008, AC-015, AC-D1, AC-D7 | Ad hoc: a sample partial result serializes exactly as in the § C9 schema example. The exit-code map returns 0/1/2/3/3/2/2 for the seven outcomes. |
| T3 | **Config and credentials (C1):** `Read-DocSyncConfig`, which never throws, applies every § C1 validation rule (DC-8), timeout default 30 and the integer range 1–300 (DC-4), resolves `outputPath` relative to the config file, and warns on unknown keys. `Get-DocSyncCredential` treats empty or whitespace as `$null`. | `Config.ps1` | T2 | FR-001, NFR-001, AC-013, AC-D4, AC-D6, AC-D11 | Ad hoc: a valid temp config gives `IsValid` with `TimeoutSec=30`. `timeout` 2.5 gives `ErrorFields` `timeout`. A missing file gives `configFile`. |
| T4 | **HTTP helper (C2), including DR-11.** `Invoke-DocSyncHttp`: TLS 1.2 `-bor`; `Invoke-WebRequest -UseBasicParsing -Method Get -MaximumRedirection 0 -TimeoutSec`; UTF-8 decoding of `RawContentStream` and `ConvertFrom-Json`. Extract status and headers into plain values, then call the pure helpers `Test-DocSyncRateLimited -StatusCode -Headers` and `Get-DocSyncFailureCategory` (§ C2 table: `rate_limited` ahead of 401/403). **DR-11: use typed `catch [System.Net.WebException]` first, then `catch [System.InvalidOperationException]`** (refused redirect: `api_error`, `Detail='redirect_not_followed'`, `StatusCode=$null`). Never use a single catch that tests `-is [InvalidOperationException]` before `WebException`, because `WebException` derives from it (N1/N2c). Header values are never returned. | `Http.ps1` | T2 | FR-007, NFR-001, NFR-003, C-4, C-5, AC-003, AC-015 | Ad hoc, with `Invoke-WebRequest` shadowed by a local function that throws: a timeout `WebException` gives `timeout`, and a bare `InvalidOperationException` gives `api_error`. The pure helpers give `rate_limited` for (429), (403, `X-RateLimit-Remaining=0`) and (403, `Retry-After`), and `authentication_failed` for a plain 403. |
| T5 | **GitHub client (C3):** `Get-GitHubSource`: check the credential, then GET repo and GET readme. Decode base64. A README 404 gives `Readme=$null` (DC-7). Any other README failure is a source failure. Bearer headers are built locally and never stored (§ C3). | `GitHubClient.ps1` | T3, T4 | FR-002, FR-007, AC-009, AC-002, AC-003, AC-D11 | Ad hoc, with `Invoke-DocSyncHttp` shadowed to return canned objects: you get a record; README 404 gives a null `Readme`; no token gives `missing_credential` with zero HTTP calls. |
| T6 | **Jira client (C4):** `Get-JiraSource`: needs both email and token. One GET with `fields=summary,description,status[,acField]`. Missing key, summary or status gives `invalid_response`. The raw description (ADF) and the AC field value go into the record. | `JiraClient.ps1` | T3, T4 | FR-003, FR-007, AC-014, AC-003, AC-D11 | Ad hoc with shadowed HTTP: you get a record; the URI contains the configured AC field; a missing status gives `invalid_response`. |
| T7 | **Confluence client (C5):** `Get-ConfluenceSource`: GET `/wiki/api/v2/pages/{id}?body-format=atlas_doc_format`. Parse `body.atlas_doc_format.value` with `ConvertFrom-Json`. A missing title or an unparseable body gives `invalid_response`. A missing body gives `Body=$null`. | `ConfluenceClient.ps1` | T3, T4 | FR-004, FR-007, AC-010, AC-003, AC-D11 | Ad hoc with shadowed HTTP: you get a record; body absent gives a null `Body`. |
| T8 | **Markdown converter (C6):** `ConvertFrom-Adf` (§ C6 mapping table, `Omitted` flag, heading offset capped at 6; DC-3, DC-10); `Get-AdfLabelledSection` (DC-2, including **DR-9**: whitespace-only and colon-only nodes are ignorable in the "all strong" test and in the end test); `ConvertTo-NormalizedMarkdown`; `Step-MarkdownHeading` (fence-aware); `Protect-DocSyncMarker`, using exactly `-replace '(?i)(<!--\s*docsync):','$1\:'` (**DR-6**, not .NET `Replace`). Pure: no I/O. | `MarkdownConverter.ps1` | T1 | FR-005, NFR-004, AC-D3, AC-D9, AC-D10 | Ad hoc: a small ADF sample with a heading, list, link, code, table, mention and extension converts as in the table with `Omitted=$true`. `**Acceptance criteria**:` is found. A mixed-case marker is neutralized. |
| T9 | **Document builder (C7):** the three section-body renderers; `New-UnavailableSectionBody`; `New-DocSyncDocument` (fixed order and markers, LF, one trailing `\n`); `Select-JiraAcceptanceCriteria` (Q-015 precedence, DC-9); `ConvertFrom-DocSyncDocument` (Q-001 rules 1–5: real markers use `-ceq`, rule 4 uses `(?i)^<!--\s*docsync:`, CRLF and BOM are tolerated, decoding is strict UTF-8). `Not Available` and `Source unavailable` are literal strings. The omission note appears only when something was omitted. | `DocumentBuilder.ps1` | T8 | FR-003, FR-005, FR-006, NFR-004, AC-001, AC-002, AC-005, AC-012, AC-D3, AC-D10 | Ad hoc: rendering the same records twice gives identical strings. The generated document parses as valid. A document with a duplicated or mixed-case marker parses as invalid. |
| T10 | **Sync engine and safe writer (C8):** `Read-ExistingOutput` (absent / valid / invalid); `Merge-DocSyncSections` (pure, § Data Flow step 5); `Write-DocSyncFileSafely -ExpectedBytes`: **DR-7** guard re-read, temp file `.<name>.<random>.tmp` in the same directory, **DR-1** `[IO.File]::Replace($tmp,$target,[NullString]::Value)` (never `$null`), or `Move` when absent; on exception, delete the temp file only if the target still exists (§ C8). `Invoke-DocSync` implements the run order (§ Data Flow steps 1–8): config failure gives 3; refusal before any HTTP gives 3 (DC-1, DC-6); per-source try/catch gives `unexpected_error`; all failed means no write and exit 2; identical bytes means no write; write failure or target changed gives `output_write_failed` and exit 2 (DC-5). | `SyncEngine.ps1` | T2, T3, T5, T6, T7, T9 | FR-006, FR-007, AC-003, AC-004, AC-005, AC-006, AC-012, AC-D7, AC-D8, A-1 | Ad hoc in `%TEMP%` with shadowed clients: the first run creates the file; the second run with changed data replaces it (temp file gone, new bytes); a non-DocSync file is left byte-identical with outcome `output_refused`. |
| T11 | **CLI and example config (C10):** `Invoke-DocSyncCli` (empty path gives `config_invalid`; top-level catch gives `unexpected_error`; exactly one stdout write; returns the exit code). `src/Sync-Documentation.ps1` (`param([string]$ConfigPath)`, not Mandatory; import the module; `exit (...)`). `docsync.config.example.json` (all mandatory keys, placeholder values, no credential fields, `outputPath` `project-documentation.md`). | `Cli.ps1`, `src/Sync-Documentation.ps1`, `docsync.config.example.json` | T10 | FR-001, FR-008, AC-D1, AC-D2, AC-D4, AC-D6 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1` (no args) prints one JSON line with all sources `not_attempted` and exits 3. With the example config and no `DOCSYNC_*` variables set, every source gets `missing_credential` and the exit code is 2 (no network). |
| T12 | **README usage section:** the exact Bypass command; config keys; env var names (§ Security); minimum read-only scopes, marked as unverified assumptions; exit codes 0–3; the summary schema; "exit 1 with empty stdout = launch failure"; DocSync owns the whole output file (DR-7); no concurrent runs; safe-replace limitations; the test command. | `README.md` | T11 | NFR-001, AC-D2, G-1 | The README section exists and matches § C10, § C8 limitations and § Security. It contains no real credentials. |
| T13 | **Implementation summary:** the files changed, the task-to-AC mapping, deviations (expected: none), ad-hoc checks actually run, and the carried-over unverified assumptions. | `docs/sdlc/KAN-4/implementation-summary.md` | T1–T12 | — | The file exists. Every listed check was actually run; none are made up. |

## Test Tasks (owner: quality-agent, stage 7)
- **Run:** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`.
- **No network:** mocked HTTP only. No real credentials; sentinel values only. Scenario details
  are in architecture § Testing Strategy. Only the essentials are listed here.

| ID | Task | Files | Depends on | Covers | Done when |
|---|---|---|---|---|---|
| Q1 | Runner and helpers: `Import-Module Pester -RequiredVersion 5.7.1 -Force` and `New-PesterConfiguration` (`Run.Exit=$true`, paths `tests/unit` and `tests/integration`). Each file has a version-guard `BeforeAll`. The network guard mocks `Invoke-WebRequest` and `Invoke-RestMethod` with `-ModuleName DocSync` to throw. Also: save and restore `DOCSYNC_*` env vars, sentinel secrets, `[Console]::SetOut/SetError` capture, a fixture loader. | `tests/Run-Tests.ps1`, `tests/TestHelpers.ps1` | T1 | NFR-003, AC-D5 | The runner reports Pester 5.7.1 and exits non-zero on any failure. |
| Q2 | Fixtures: synthetic JSON in the *assumed* vendor shapes (GitHub repo and readme; a Jira issue with a KAN-4-style bold label; a Confluence page with ADF containing a macro, image, mention and table). Golden `expected/*.md` files are **hand-authored from the § Data Flow format** (not copied from generator output), with LF and no BOM. | `tests/fixtures/**` | T1 (`-text` rule) | AC-001, AC-D3, AC-D9 | The files are committed-ready. `git check-attr text` reports `unset`. |
| Q3 | `unit/Config.Tests.ps1`: each mandatory key missing or invalid; timeout absent gives 30; 1 and 300 accepted; 0, 301, 2.5, `"30"` and `true` rejected; https and user-info rules; the example config is valid and has no credential-like keys or values. | | T3, Q1 | AC-013, AC-D4, AC-D6 | Passes. |
| Q4 | `unit/Http.Tests.ps1`: through mocked **`Invoke-WebRequest`**, a timeout `WebException` gives `timeout` (**DR-11** regression), a bare `InvalidOperationException` gives `api_error` with `redirect_not_followed`, non-JSON gives `invalid_response`, a UTF-8 body decodes correctly, and the parameters include `-Method Get`, `-MaximumRedirection 0` and `-TimeoutSec`. The pure helpers give `rate_limited` for 429, for 403 with remaining 0 and for 403 with `Retry-After`; 401/403 give `authentication_failed`, 404 gives `not_found`, 500 gives `api_error`. | | T4, Q1 | AC-003, AC-015, C-4, C-5 | Passes. |
| Q5 | Client tests (`GitHubClient`, `JiraClient`, `ConfluenceClient`), mocking `Invoke-DocSyncHttp`: a full record each; optional fields null; README 404 gives Not Available; README 500 is a failure; a missing mandatory field gives `invalid_response`; a missing credential makes zero HTTP calls; the Jira `fields` query includes the AC field. | 3 files in `unit/` | T5–T7, Q1, Q2 | AC-002, AC-003, AC-009, AC-010, AC-014, AC-D11 | Passes. |
| Q6 | `unit/MarkdownConverter.Tests.ps1`: each § C6 table row; the `Omitted` flag; mixed-case and extra-space marker neutralization (DR-6); label rule with heading, bold, `**Acceptance criteria**:` (DR-9) and no label; end rules. | | T8, Q1 | AC-D9, AC-D10 | Passes. |
| Q7 | `unit/DocumentBuilder.Tests.ps1`: the golden byte match; rendering twice gives identical output; the literals `Not Available` and `Source unavailable`; Q-015 precedence (field wins, empty field falls back, neither); parser valid cases (including CRLF and placeholder documents) and invalid cases (missing, duplicate or out-of-order section, mixed-case look-alike, empty, invalid UTF-8). | | T9, Q2 | AC-001, AC-002, AC-005, AC-D3, AC-D10 | Passes. |
| Q8 | `unit/SyncEngine.Tests.ps1`: the merge table; **a real `Replace` over an existing file in TestDrive** (new bytes, temp file gone; DR-1); the guard for a target changed after the pre-check, or created after an "absent" pre-check, gives no write (DR-7); a read-only target gives `write_error` with the original intact; all failed means no file is created; refusal makes zero client calls. | | T10, Q1 | AC-004, AC-006, AC-012, AC-D8 | Passes. |
| Q9 | `unit/Output.Tests.ps1`: the exit-code map; summary schema, key order and depth; `not_attempted` for config failure and refusal; `rate_limited` serialized. | | T2, Q1 | AC-015, AC-D1, AC-D7 | Passes. |
| Q10 | `integration/Sync.Integration.Tests.ps1`: `Invoke-DocSyncCli` with mocked `Invoke-DocSyncHttp`, scenarios 1–11 of § Testing Strategy. Covers all succeed, missing fields, each failure category (including `rate_limited`), all fail with and without an existing doc, a repeat run giving identical bytes, changed data over an existing file, partial over an existing doc, refusal, a missing credential, sentinel absence, and exactly one JSON document on stdout with no `*.log` or leftover `*.tmp` (DR-10). | | T11, Q1, Q2 | AC-001–AC-006, AC-008, AC-012, AC-015, AC-D1, AC-D3, AC-D7, AC-D8, AC-D11 | Passes. |
| Q11 | `integration/Cli.Process.Tests.ps1`: a real child `powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1` (Bypass is mandatory). Cases: invalid config gives 3; no args gives 3 with no prompt; refusal gives 3 with the file unchanged; all `DOCSYNC_*` variables cleared gives 2. Each case asserts that stdout is exactly one JSON document. | | T11, Q1 | AC-D1, AC-D2, AC-D6, AC-D7, AC-D8 | Passes. |
| Q12 | Stage-7 review checks (not Pester): scan the full diff for the sentinel values and credential patterns (DR-8); confirm the component separation (C1–C10 files, no cross-layer calls); confirm the unverified assumptions below are recorded as still unverified. | `verification-report.md` | Q1–Q11 | AC-008, AC-011, NFR-001/G-1 | Recorded in the verification report with real evidence. |

### AC and AC-D to test mapping
| AC | Test(s) | AC | Test(s) |
|---|---|---|---|
| AC-001 | Q7, Q10 | AC-D1 | Q9, Q10, Q11 |
| AC-002 | Q5, Q7, Q10 | AC-D2 | Q11 |
| AC-003 | Q4, Q5, Q10 | AC-D3 | Q7, Q10 |
| AC-004 | Q8, Q10 | AC-D4 | Q3 |
| AC-005 | Q7, Q10 | AC-D5 | Q1 (network guard), full suite repeat run |
| AC-006 | Q8, Q10 | AC-D6 | Q3, Q11 |
| AC-007 | Q10 scenarios 1, 2, 3, 5, 6 (minimum list) | AC-D7 | Q9, Q10, Q11 |
| AC-008 | Q10 (sentinels), Q3 (example config), Q12 (diff scan) | AC-D8 | Q8, Q10, Q11 |
| AC-009 | Q5, Q10 | AC-D9 | Q6 |
| AC-010 | Q5, Q10 | AC-D10 | Q6, Q7 |
| AC-011 | Q12 (inspection), unit suites run in isolation | AC-D11 | Q5, Q10, Q11 |
| AC-012 | Q8, Q10 | G-1 read-only scopes | Q12 review only (can't be tested) |
| AC-013 | Q3, Q11 | | |
| AC-014 | Q5, Q10 | | |
| AC-015 | Q4, Q9, Q10 | | |

## Unverified Assumptions — Verification Point
These are carried from design-review.md cycle 2. A mocked test passing does **not** verify any
of them. Live calls with real credentials are **not planned**; they happen only if the human
approves them later.

| # | Assumption | Verification point |
|---|---|---|
| U1 | GitHub `/repos/{o}/{r}` and `/readme` shapes (base64 `content`, `encoding`), `X-GitHub-Api-Version: 2022-11-28`, README 404 when absent, README size limits | Stage 6: the code matches § Source requests. Stage 7: the fixtures are checked against current GitHub docs. Post-merge: an optional manual live check. |
| U2 | Rate-limit signals (GitHub 429, or 403 with `X-RateLimit-Remaining: 0` or `Retry-After`; Atlassian 429 with `Retry-After`) | Stage 7: vendor docs. Post-merge: an optional live check. |
| U3 | GitHub fine-grained PAT permission names (Metadata and Contents, read-only) | Stage 7: vendor docs, recorded in the README. Post-merge: the operator provisions the token. |
| U4 | Jira v3 issue response (`key`, `fields.summary`, `fields.status.name`, ADF description); unknown field IDs ignored; custom-field value shape | Stage 7: vendor docs. Post-merge: an optional live check against KAN-4. |
| U5 | Confluence v2 `pages/{id}?body-format=atlas_doc_format` (`title`, `body.atlas_doc_format.value` as a JSON string) | Stage 7: vendor docs. Post-merge: an optional live check. |
| U6 | Atlassian scope names (`read:jira-work`, `read:page:confluence`), gateway URL forms, Basic auth with scoped tokens | Stage 7: vendor docs. Post-merge: operator provisioning and an optional live check. |
| U7 | ADF node and mark names (§ C6), the exact ADF shape of KAN-4's bold label | Stage 6: the converter matches the table. Stage 7: vendor docs. Post-merge: an optional live check against KAN-4. |
| U8 | TLS 1.2 negotiation with vendor endpoints | Post-merge manual live check only. |
| U9 | `[IO.File]::Replace` atomicity and its rare partial-failure states | Stage 6: confirm the limitation is documented (README, § C8). Not tested further, by design. |

## Out of Scope
- Live API calls or real credentials in tests or verification (unless the human approves later).
- Retries or `Retry-After` handling, GitHub Enterprise, file locking or concurrent runs,
  scheduling or background mode, and writing to any source system.
- PowerShell 7, Pester 6 migration, new modules, classes or other dependencies.
- Changing execution policy at any scope other than the per-process `-ExecutionPolicy Bypass`.
- The optional `.gitattributes` `eol=lf` entry for a committed generated document (needs
  separate approval).
- Mirroring Q-014 to Q-021 or AC-D criteria into Jira.
- Commits, pushes, PR creation and merge. These belong to stage 8, and each needs its own
  approval.
