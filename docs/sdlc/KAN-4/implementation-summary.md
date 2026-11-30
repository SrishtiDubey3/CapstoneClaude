# Implementation Summary — KAN-4 (DocSync)
Stage 5 (Implementation), developer-agent, 2026-11-30. Branch: `feature/KAN-4-docsync` (unchanged; nothing staged or committed).

Based on these approved artifacts (hashes re-checked with `git hash-object` before any code was written; all match approvals.md):
requirements.md `0fcca0c…`, architecture.md rev 2 `ee91ac9…`, design-review.md cycle 2 `b8fbb9d…`, impl-plan.md `b589762…`.
None of these files, nor approvals.md or any framework file (CLAUDE.md, `.claude/**`, docs/agent-framework-design.md, .mcp.json), was modified.

## Tasks completed

| Task | Status | Notes |
|---|---|---|
| T0 | n/a (orchestrator) | Branch already created |
| T1 | Done | `.gitattributes` + `tests/fixtures/** -text`; `src/DocSync/` with loader and 10 component files. Test directories not created (see Deviations D12) |
| T2 | Done | Output (C9) |
| T3 | Done | Config and credentials (C1) |
| T4 | Done | HTTP helper (C2), including DR-11 |
| T5 | Done | GitHub client (C3) |
| T6 | Done | Jira client (C4) |
| T7 | Done | Confluence client (C5) |
| T8 | Done | Markdown converter (C6), including DR-6 and DR-9 |
| T9 | Done | Document builder (C7) |
| T10 | Done | Sync engine and safe writer (C8), including DR-1 and DR-7 |
| T11 | Done | CLI, entry script, example config (C10) |
| T12 | Done | README "DocSync Usage (KAN-4)" section appended; existing sections untouched |
| T13 | Done | This file |
| Q1–Q12 | Not started (quality-agent, stage 7) | No Pester tests were written or run |

## Files changed

| File | Change | Purpose |
|---|---|---|
| `.gitattributes` | modified (+2 lines) | Adds `tests/fixtures/** -text` (DR-4) with a comment; the `*.sh text eol=lf` line is kept |
| `README.md` | modified (+118 lines, appended only) | DocSync usage: Bypass command, config keys, env vars, unverified read-only scopes, exit codes, summary schema, launch-failure note, file ownership, no concurrent runs, safe-replace limitations, test command |
| `docsync.config.example.json` | new | Credential-free example with all mandatory keys and placeholder values; `outputPath` `project-documentation.md` |
| `src/Sync-Documentation.ps1` | new | Thin entry script: `param([string]$ConfigPath)` (not Mandatory), imports the module, `exit (Invoke-DocSyncCli ...)` |
| `src/DocSync/DocSync.psm1` | new | Loader: dot-sources C9, C1, C2, C3, C4, C5, C6, C7, C8, C10 in fixed order; exports 30 public functions |
| `src/DocSync/Output.ps1` | new | C9: stdout/stderr writers, exit-code map, summary object and JSON (`-Depth 5 -Compress`) |
| `src/DocSync/Config.ps1` | new | C1: `Read-DocSyncConfig` (never throws; all C1 validation rules), `Get-DocSyncCredential` |
| `src/DocSync/Http.ps1` | new | C2: `Invoke-DocSyncHttp` (single `Invoke-WebRequest` call site), `Test-DocSyncRateLimited`, `Get-DocSyncFailureCategory` |
| `src/DocSync/GitHubClient.ps1` | new | C3: `Get-GitHubSource` |
| `src/DocSync/JiraClient.ps1` | new | C4: `Get-JiraSource` |
| `src/DocSync/ConfluenceClient.ps1` | new | C5: `Get-ConfluenceSource` |
| `src/DocSync/MarkdownConverter.ps1` | new | C6: `ConvertFrom-Adf`, `Get-AdfLabelledSection`, `ConvertTo-NormalizedMarkdown`, `Step-MarkdownHeading`, `Protect-DocSyncMarker` |
| `src/DocSync/DocumentBuilder.ps1` | new | C7: section bodies, placeholder, document assembly, Q-001 parser, Q-015 precedence |
| `src/DocSync/SyncEngine.ps1` | new | C8: `Invoke-DocSync`, `Read-ExistingOutput`, `Merge-DocSyncSections`, `Write-DocSyncFileSafely` |
| `src/DocSync/Cli.ps1` | new | C10: `Invoke-DocSyncCli` |
| `docs/sdlc/KAN-4/implementation-summary.md` | new | This stage-5 artifact |

All `.ps1`/`.psm1` files are ASCII-only (checked; see S1). No new dependencies: built-in cmdlets and .NET Framework only.

## DR-11 location

`src/DocSync/Http.ps1`, function `Invoke-DocSyncHttp` (line 45):
- line 57–59: `try { $response = Invoke-WebRequest ... }`, the only `Invoke-WebRequest` call in `src/`
- **line 60: `catch [System.Net.WebException] { ... }`**, the first handler
- **line 76: `catch [System.InvalidOperationException] { ... }`**, the second handler (`api_error`, `Detail='redirect_not_followed'`, `StatusCode=$null`)

There is no single catch that tests `-is [InvalidOperationException]`. Smoke check S3 confirms a timeout `WebException` maps to `timeout` and a bare `InvalidOperationException` maps to `api_error`.

## Traceability (requirements → implementation)

| ID | File : function(s) |
|---|---|
| FR-001 | Config.ps1 : `Read-DocSyncConfig`; Cli.ps1 : `Invoke-DocSyncCli`; `src/Sync-Documentation.ps1`; `docsync.config.example.json` |
| FR-002 | GitHubClient.ps1 : `Get-GitHubSource`; DocumentBuilder.ps1 : `New-GitHubSectionBody` |
| FR-003 | JiraClient.ps1 : `Get-JiraSource`; DocumentBuilder.ps1 : `New-JiraSectionBody`, `Select-JiraAcceptanceCriteria`; MarkdownConverter.ps1 : `Get-AdfLabelledSection` |
| FR-004 | ConfluenceClient.ps1 : `Get-ConfluenceSource`; DocumentBuilder.ps1 : `New-ConfluenceSectionBody` |
| FR-005 | MarkdownConverter.ps1 : `ConvertFrom-Adf`, `ConvertTo-NormalizedMarkdown`, `Step-MarkdownHeading`; DocumentBuilder.ps1 : `New-DocSyncDocument` |
| FR-006 | DocumentBuilder.ps1 : `New-DocSyncDocument`, `ConvertFrom-DocSyncDocument`; SyncEngine.ps1 : `Read-ExistingOutput`, `Merge-DocSyncSections`, `Write-DocSyncFileSafely`, `Invoke-DocSync` (identical-bytes skip) |
| FR-007 | Http.ps1 : `Invoke-DocSyncHttp`, `Get-DocSyncFailureCategory`, `Test-DocSyncRateLimited`; clients; SyncEngine.ps1 : `Invoke-DocSync` (per-source try/catch, all-failed rule) |
| FR-008 | Output.ps1 : `New-DocSyncSummary`, `ConvertTo-DocSyncSummaryJson`, `Get-DocSyncExitCode`; Cli.ps1 : `Invoke-DocSyncCli` |
| NFR-001 | Config.ps1 : `Get-DocSyncCredential` (env vars only); clients build auth headers locally, never stored; Output.ps1 : `New-DocSyncSourceFailure` (fixed templates, no values); Config.ps1 rejects URL user-info; Http.ps1 `-MaximumRedirection 0` |
| NFR-002 | One file per component C1–C10 under `src/DocSync/`; loader `DocSync.psm1` has no logic |
| NFR-003 | Http.ps1 : `Invoke-DocSyncHttp` is the single HTTP seam; C6/C7 are pure |
| NFR-004 | MarkdownConverter.ps1 : `ConvertTo-NormalizedMarkdown`; DocumentBuilder.ps1 : `New-DocSyncDocument` (fixed order, LF, one trailing LF); SyncEngine.ps1 : UTF-8 without BOM + byte comparison |
| AC-001 | `Merge-DocSyncSections` + `New-DocSyncDocument` (three sections) |
| AC-002 | DocumentBuilder.ps1 : `Format-DocSyncSingleLine`, `Format-DocSyncBlock` (`Not Available`); GitHubClient README 404 (DC-7) |
| AC-003 | Http.ps1 categories; clients return sanitized failures; SyncEngine.ps1 keeps the successful sources |
| AC-004 | SyncEngine.ps1 : `Invoke-DocSync` step 4 (no write, outcome `failed`, exit 2) |
| AC-005 | SyncEngine.ps1 : identical-bytes skip; DocumentBuilder.ps1 : one marker pair per source, parser rejects duplicates |
| AC-006 | SyncEngine.ps1 : `Write-DocSyncFileSafely` (`[IO.File]::Replace` with `[NullString]::Value`, DR-1) |
| AC-007 | Stage 7 (tests); not implemented here |
| AC-008 | No credential in config, records, results, summary or diagnostics; example config is credential-free |
| AC-009 | GitHubClient.ps1 : description, default branch, README |
| AC-010 | ConfluenceClient.ps1 : title, ADF body |
| AC-011 | Component split; clients don't call C6/C7; C6/C7 don't call C2 |
| AC-012 | SyncEngine.ps1 : `Merge-DocSyncSections` (verbatim previous body, or `New-UnavailableSectionBody`); per-source category in the summary |
| AC-013 | Config.ps1 : `Read-DocSyncConfig` (mandatory keys, timeout default 30); SyncEngine.ps1 step 1 stops before HTTP and output I/O |
| AC-014 | JiraClient.ps1 (key, summary, status, description, AC field); DocumentBuilder.ps1 : `New-JiraSectionBody` |
| AC-015 | Output.ps1 : summary with `successful` / `unsuccessful` / `not_attempted` and the nine categories |
| AC-D1 | Output.ps1 : `Write-DocSyncStdout` (only stdout writer), `Write-DocSyncDiagnostic` (only stderr writer); Cli.ps1 writes exactly once; no log file |
| AC-D2 | `src/Sync-Documentation.ps1` (single run, non-Mandatory parameter, `exit`) |
| AC-D3 | DocumentBuilder.ps1 / MarkdownConverter.ps1 (no run-specific values; deterministic normalization) |
| AC-D4 | `docsync.config.example.json`; Config.ps1 reads no credential keys |
| AC-D5 | Http.ps1 single seam (tests are stage 7) |
| AC-D6 | Config.ps1 : timeout 1–300 whole numbers, else `timeout` error; SyncEngine.ps1 step 1; Output.ps1 exit 3 |
| AC-D7 | Output.ps1 : `Get-DocSyncExitCode`; SyncEngine.ps1 step 8 |
| AC-D8 | SyncEngine.ps1 : `Read-ExistingOutput` + `output_refused` before any HTTP; `Write-DocSyncFileSafely` guard re-check (DR-7) |
| AC-D9 | MarkdownConverter.ps1 : `Add-AdfBlock` / `ConvertTo-AdfInline` mapping table, `Omitted` flag; DocumentBuilder.ps1 omission note |
| AC-D10 | DocumentBuilder.ps1 : `Select-JiraAcceptanceCriteria`; MarkdownConverter.ps1 : `Get-AdfLabelledSection`, `Test-AdfAllStrong` (DR-9) |
| AC-D11 | Clients check credentials before any request (`missing_credential`); engine continues with the other sources |

## Deviations from the plan / architecture (implementation-level; no design change)

| # | Deviation | Reason |
|---|---|---|
| D1 | Config regexes are anchored with `\z` instead of `$` (for example `^[A-Z][A-Z0-9_]+-[1-9][0-9]*\z`) and matched case-sensitively (`-cmatch`) | .NET `$` also matches before a trailing `\n`, so `"KAN-4\n"` would pass. `\z` enforces the approved patterns exactly |
| D2 | Base-URL validation also rejects whitespace and a literal `?` or `#` | Rejects empty query or fragment markers that `System.Uri` reports as empty; same intent as "no query or fragment" |
| D3 | `Invoke-DocSync` takes an extra optional `-Result` parameter | Lets `Invoke-DocSyncCli` report "the sources keep whatever state they reached" after an unexpected exception. The `-ConfigPath` contract is unchanged |
| D4 | `ConvertFrom-DocSyncDocument` has a second parameter set, `-Bytes`, alongside `-Text` | Q-001 rule 1 (strict UTF-8, `UTF8Encoding($false,$true)`) needs bytes. `Read-ExistingOutput` uses `-Bytes` |
| D5 | `Select-JiraAcceptanceCriteria` always returns `@{ Markdown; Omitted }`; "Not Available" is `Markdown='Not Available'`, `Omitted=$false` | One return shape for callers. The literal text is unchanged |
| D6 | The DC-9 diagnostic (unsupported field type) is written by `Get-JiraSource`, not C7 | Only the client knows the configured field ID, and C7 stays pure. The diagnostic names only the field ID |
| D7 | `New-JiraSectionBody` derives `FieldConfigured` as `$null -ne Data.AcceptanceCriteriaField` | The contract gives it only `-Data`. "Not configured" and "configured but not returned" both produce `$null` and the same fallback, so behaviour is identical |
| D8 | On a write exception, the temp file is kept only when a target that existed at the pre-check has disappeared; in the new-file (`Move`) case it is always deleted | Reads "no longer exists" as "existed before". A new-file failure has no content to recover |
| D9 | The internal helpers `New-DocSyncResult` and `New-DocSyncSourceFailure` live in Output.ps1 (C9) | Clients and the engine share the fixed diagnostic templates (`"<source>: <category> (HTTP n)"`, redirect text) without a new file or component |
| D10 | `unexpected_error` and `write_error` diagnostics include the exception **type name** (never its message) | Aids diagnosis without leaking URLs or values |
| D11 | An empty `-ConfigPath` reports `errorFields: ["configFile"]` | Same field name C1 uses for a missing file. The plan only required `config_invalid` |
| D12 | T1 "directory skeleton": only `src/DocSync/` was created. `tests/` directories, `Run-Tests.ps1`, `TestHelpers.ps1` and fixtures were **not** created | The plan assigns those files to Q1/Q2 (quality-agent). T1's Files column lists only `.gitattributes` and `src/DocSync/*.ps1`, and git doesn't track empty directories. Left to stage 7 |
| D13 | The example config sets `"jiraAcceptanceCriteriaField": null` instead of the architecture sample's `customfield_10042` | Q-006: no universal custom-field ID may be assumed. `null` is valid (not configured) and still shows the key |
| D14 | `Invoke-DocSyncHttp` strips a leading U+FEFF before `ConvertFrom-Json`, and `-TimeoutSec` carries `ValidateRange(1,300)` | Robust UTF-8 decoding; the range matches C1 validation |

## Sanity checks run (no network, no real credentials, no Pester)

All of these ran with `powershell.exe -NoProfile -ExecutionPolicy Bypass` (process scope; `Set-ExecutionPolicy` was never used). The scratch scripts are in `C:\Temp\docsync-sanity\`, outside the repository and not deliverables. Before running the CLI, the harness removed every `DOCSYNC_*` variable from its process, and `env` showed none set in the parent anyway. No sentinel or fake credential was needed.

| # | Command | Result |
|---|---|---|
| S1 (a) | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\docsync-sanity\check-ab.ps1`: `[System.Management.Automation.Language.Parser]::ParseFile` on all 12 `src/**/*.ps1, *.psm1`, plus a non-ASCII byte count | Exit 0. **0 parse errors** in every file; **0 non-ASCII bytes** in every file |
| S2 (b) | Same script: `Import-Module src\DocSync\DocSync.psm1 -Force; Get-Command -Module DocSync` | Imported without error. **30 exported functions**: ConvertFrom-Adf, ConvertFrom-DocSyncDocument, ConvertTo-DocSyncSummaryJson, ConvertTo-NormalizedMarkdown, Get-AdfLabelledSection, Get-ConfluenceSource, Get-DocSyncCredential, Get-DocSyncExitCode, Get-DocSyncFailureCategory, Get-GitHubSource, Get-JiraSource, Invoke-DocSync, Invoke-DocSyncCli, Invoke-DocSyncHttp, Merge-DocSyncSections, New-ConfluenceSectionBody, New-DocSyncDocument, New-DocSyncSummary, New-GitHubSectionBody, New-JiraSectionBody, New-UnavailableSectionBody, Protect-DocSyncMarker, Read-DocSyncConfig, Read-ExistingOutput, Select-JiraAcceptanceCriteria, Step-MarkdownHeading, Test-DocSyncRateLimited, Write-DocSyncDiagnostic, Write-DocSyncFileSafely, Write-DocSyncStdout |
| S3 (c1) | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 -ConfigPath C:\Temp\docsync-sanity\invalid.config.json` (http `jiraBaseUrl`, no `jiraIssueKey`, `timeout` 2.5) | **Exit 3**. stdout was 1 line of valid JSON: `{"outcome":"config_invalid","exitCode":3,"sources":{"github":{"status":"not_attempted","failureCategory":null},"jira":{...not_attempted...},"confluence":{...not_attempted...}},"errorFields":["jiraBaseUrl","jiraIssueKey","timeout"],"outputUpdated":false}`. stderr: `DocSync: config: invalid field 'jiraBaseUrl'` / `'jiraIssueKey'` / `'timeout'` |
| S4 (c2) | Same, `-ConfigPath C:\Temp\docsync-sanity\does-not-exist.json` | **Exit 3**, 1 JSON line, all `not_attempted`, `errorFields:["configFile"]` |
| S5 (T11) | Same, with no `-ConfigPath` | **Exit 3**, no prompt, 1 JSON line, all `not_attempted`, `errorFields:["configFile"]`. stderr: `DocSync: config: no configuration path given (use -ConfigPath)` |
| S6 (T11) | Same, `-ConfigPath docsync.config.example.json`, all `DOCSYNC_*` removed | **Exit 2**, 1 JSON line: `outcome":"failed"`, all three `unsuccessful` / `missing_credential`, `outputUpdated:false`. No request is possible (the credential check comes first). `project-documentation.md` **was not created** (A-1) |
| S7 (d) | `C:\Temp\docsync-sanity\check-d-smoke.ps1`: `ConvertFrom-Json` of the example config, plus key and value scans for `token\|password\|secret\|apikey\|credential\|auth` and token-like values | Parses as JSON with 9 keys. **0 credential-like keys, 0 credential-like values**. `Read-DocSyncConfig` returns `IsValid=True`, `TimeoutSec=30`, `OutputPath` resolved next to the config file |
| S8 (T4, DR-11) | Same script: `Invoke-WebRequest` shadowed inside the module scope, so no network | Timeout `WebException` gives `Category=timeout`. Bare `InvalidOperationException` gives `Category=api_error`, `Detail=redirect_not_followed`, `StatusCode=$null`. `Test-DocSyncRateLimited`: 429, 403 with `X-RateLimit-Remaining=0` and 403 with `Retry-After` all `True`. Plain 403 gives `authentication_failed`. Exit-code map: `0/1/2/3/3/2/2` |
| S9 (T8/T9) | Same script: fake ADF with heading, link with a space, mention, list, code block, table with `\|`, extension, a bold `**Acceptance criteria**:` label (colon outside the bold) and a mixed-case forged marker | `Omitted=True`; heading demoted to `####`; link `%20`; table `x\|y`; label found (DR-9); forged marker written as `<!-- DOCSYNC\:section ...` (DR-6). Rendering twice gives identical output, no CR, exactly one trailing LF. The generated document parses as valid; appending a mixed-case marker line or a duplicate section marker makes it invalid |
| S10 (T10) | Same script, in `C:\Temp\docsync-sanity\out` (deleted afterwards) | Create (Move): `Written=True`. Re-read: `valid`. Replace over the existing file: `Written=True`, new bytes present, **0 leftover `.tmp`** (DR-1). Stale `ExpectedBytes`: `Written=False`, `Reason=target_changed` (DR-7). A non-DocSync file gives state `invalid` |
| S11 (T1) | `git check-attr text tests/fixtures/expected/x.md` | `text: unset`. `*.sh` still `text: set` |

Note: in S3–S6 the harness captured child stderr with PS 5.1 `2>`, which wraps the first native stderr line in a `NativeCommandError` record. That wrapper comes from the harness. DocSync wrote only the `DocSync: ...` lines.

These are ad-hoc sanity checks, not the stage-7 test suite. No Pester run was performed.

## Findings fixed
- **DR-11** (design review cycle 2, MINOR, non-blocking): fixed. Typed `catch [System.Net.WebException]` comes before `catch [System.InvalidOperationException]` (Http.ps1:60, :76). Sanity-checked in S8; stage 6 verifies it, and Q4 covers the regression test.
- **CR-1** (code review, MAJOR) and **CR-2** (code review, MINOR): fixed in fix cycle 1; see "Fix cycle 1 (CR-1, CR-2)". CR-3, CR-4 and CR-5 are deferred to stage 8. There are no verification findings yet (stage 7 hasn't run).

## Fix cycle 1 (CR-1, CR-2)
Date 2026-11-30. Trigger: stage 6 code review `code-review.md` (hash `078f69b5b9137ff99ff424a0bc98e03a6fbcd6b4`, verdict PASS with CR-1 MAJOR and CR-2 to CR-5 MINOR). The human authorized targeted corrections for CR-1 and CR-2 only. Preconditions were re-checked: stages 1–4 are still APPROVED with unchanged hashes (`0fcca0c…`, `ee91ac9…`, `b8fbb9d…`, `b589762…`). Stage 5's earlier approval is INVALIDATED in approvals.md by the orchestrator; the developer-agent didn't edit approvals.md.

### Changes (minimum, as documented in code-review.md)
| Finding | File:line | Change |
|---|---|---|
| CR-1 (MAJOR) | `src/DocSync/MarkdownConverter.ps1:442-443` (comment), **`:447`** (`Protect-DocSyncMarker`) | U+FEFF is removed **before** the marker neutralization: `return (($Text -replace [string][char]0xFEFF, '') -replace '(?i)(<!--\s*docsync):', '$1\:')`. The fix is exactly the one the review specifies. |
| CR-2 (MINOR) | `src/DocSync/DocumentBuilder.ps1:55` (comment), **`:56`** (`Select-JiraAcceptanceCriteria`, string branch) | A plain-string AC field value now goes through the same chain as the README: `Format-DocSyncBlock -Markdown (Step-MarkdownHeading -Text (ConvertTo-NormalizedMarkdown -Text $fieldValue) -Offset 3)`. Existing functions are reused; no new helper. |

Coverage of the CR-1 fix. Every source-derived text path reaches `Protect-DocSyncMarker`:
- GitHub description and the other single-line fields (key, summary, status, title, branch): via `Format-DocSyncSingleLine`.
- Converted ADF (Jira description, Jira AC, Confluence body) and string AC values: via `Format-DocSyncBlock`.
- README: it was already normalized before protection (the review states it wasn't affected), and it also passes through the fixed function now.

Not applied: the review's **optional** hardening (stripping U+FEFF inside `ConvertFrom-DocSyncDocument` before the rule 2–4 checks). It is outside "minimum necessary"; the remaining risk is a *hand-edited* carried-forward section. No other application file changed. README.md and `.gitattributes` were not touched.

### Verification evidence (targeted only; offline; no credentials; no Pester)
Command: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\docsync-fix1\fix-checks.ps1`, exit **0**. The script imports the module and shadows `Get-GitHubSource`, `Get-JiraSource` and `Get-ConfluenceSource` in module scope with mocked records, so no HTTP is possible. It runs `Invoke-DocSync` twice against a temp config in `%TEMP%\docsync-fix1-<guid>`, which is removed in `finally`.

| Check | Key output |
|---|---|
| (a) parse modified files | `MarkdownConverter.ps1 parseErrors=0 nonAsciiBytes=0`; `DocumentBuilder.ps1 parseErrors=0 nonAsciiBytes=0` |
| (b) CR-1 forgery (review K5 input): U+FEFF inside marker look-alikes in the GitHub description (`jira:begin`), a Jira ADF paragraph (`confluence:end`) and a Confluence ADF paragraph (`github:end`) | `Protect-DocSyncMarker changed U+FEFF input: True` (before the fix the review recorded `False`). Each of the 7 real marker lines occurs **exactly once**. `U+FEFF chars in output=0`. `own output parses valid=True` (before the fix: `False`, two copies). Forged lines are written neutralized: `<!-- docsync\:section jira:begin -->`, `<!-- docsync\:section confluence:end -->`, `<!-- docsync\:section github:end -->`. Run 1: `outcome=success exit=0 outputUpdated=True`. **Run 2 accepted:** `outcome=success exit=0 outputUpdated=False` (no `output_refused`) |
| (c) CR-2: string AC field `"# H1\n\ntext\n\n## H2"` | It renders under `### Acceptance Criteria` as `#### H1`, `text`, `##### H2`. Level-1/2 `H1`/`H2` headings in the document: 0 |
| (d) regression: render twice with identical mocked data | `run1/run2 bytes identical=True CR bytes=0 endsWithSingleLF=True` |
| cleanup | `cleanup: work dir removed=True` |

On the first run, the check script's *display* filter for the "forged lines" listing was wrong: it printed the real markers. The filter was corrected and the script re-run. All results above come from the final run (exit 0). The counts and validity results never depended on that filter.

### Implementation fingerprint (approvals.md method)
Method, confirmed to reproduce the previous value exactly:
1. Take the 15 files `src/Sync-Documentation.ps1`, `src/DocSync/*`, `docsync.config.example.json`, `README.md` and `.gitattributes`.
2. Sort them by path, **case-insensitively** (`.gitattributes`, `docsync.config.example.json`, `README.md`, `src/...`).
3. Write one line `"<git hash-object>  <path>"` per file, with LF line endings and a trailing LF.
4. Run `git hash-object --stdin` on that list.

Applied to byte-exact reconstructions of the two pre-fix files, it gives `68f1ec3ccf2f1cf95123cf10d30a82c5387a6e3c`. That matches approvals.md, so it confirms both the method and that only these two files changed.

| | Value |
|---|---|
| Previous fingerprint (stage 5 approval, invalidated) | `68f1ec3ccf2f1cf95123cf10d30a82c5387a6e3c` |
| **New fingerprint (after fix cycle 1)** | **`cb1b3c8f6f93ff53a4bbda4483835b51efa474e7`** |
| Changed blobs | `src/DocSync/DocumentBuilder.ps1` `5f13caa…` → `5544ae672935df691627eb53ad10636e75de84c1`; `src/DocSync/MarkdownConverter.ps1` `7b0d49a…` → `105dc5ba6c5ae07abfe93922dfc6fdbb1a6eb3e7` |

### Deferred and retained
- **CR-3, CR-4, CR-5** (README documentation corrections) are **deferred to stage 8**, as the human decided. README.md was not modified in this cycle.
- **U1–U9** remain exactly as stated in code-review.md ("U1–U9 vendor assumptions"). The items marked UNVERIFIED there are still UNVERIFIED. No live vendor call was made, and no live API compatibility is claimed.
- The stage 7 regression tests recommended by the review (Q6/Q7: U+FEFF marker look-alikes in a GitHub description and an ADF paragraph, plus string-AC heading demotion) belong to the quality-agent.

## Unverified vendor assumptions carried forward (still UNVERIFIED)
No live vendor call was made. Nothing here claims live API compatibility. The fixtures and mocks in stage 7 will prove behaviour only against these assumptions.

| # | Assumption | Where it is encoded |
|---|---|---|
| U1 | GitHub `/repos/{o}/{r}` and `/readme` shapes (base64 `content`, `encoding`), `X-GitHub-Api-Version: 2022-11-28`, README 404 when absent, README size limits | GitHubClient.ps1 |
| U2 | Rate-limit signals: GitHub 429, or 403 with `X-RateLimit-Remaining: 0` or `Retry-After`; Atlassian 429 with `Retry-After` | Http.ps1 : `Test-DocSyncRateLimited` |
| U3 | GitHub fine-grained PAT permission names (Metadata and Contents, read-only) | README only |
| U4 | Jira v3 `issue/{key}?fields=...` (`key`, `fields.summary`, `fields.status.name`, ADF `description`); unknown field IDs ignored; custom-field value shape | JiraClient.ps1 |
| U5 | Confluence v2 `pages/{id}?body-format=atlas_doc_format` (`title`, `body.atlas_doc_format.value` as a JSON string) | ConfluenceClient.ps1 |
| U6 | Atlassian scope names (`read:jira-work`, `read:page:confluence`), gateway URL forms, Basic auth with scoped tokens | README; clients (Basic header) |
| U7 | ADF node and mark names in the C6 table; the exact ADF shape of KAN-4's bold label | MarkdownConverter.ps1 |
| U8 | TLS 1.2 negotiation with the vendor endpoints | Http.ps1 (`SecurityProtocol -bor Tls12`) |
| U9 | `[IO.File]::Replace` atomicity and its rare partial-failure states | SyncEngine.ps1 : `Write-DocSyncFileSafely`; documented in the README "Safe-replace limitations" |

## Known limitations
- No automated tests exist yet (stage 7). Only the ad-hoc sanity checks above were run.
- The README's pre-existing "Status" section still says the application "hasn't been implemented yet". It was left unchanged because only additions to the README were authorized; stage 8 or the human may update it.
- README conversion demotes ATX headings only. Setext headings (`===` / `---` underlines) are not demoted. An unclosed code fence in a README carries into the rendered document.
- CR-1's optional hardening was not applied, so `ConvertFrom-DocSyncDocument` doesn't strip U+FEFF before its line checks. A *hand-edited* carried-forward section containing a U+FEFF marker look-alike could still become a real marker after the next normalization. DocSync's own output can no longer produce one (fix cycle 1).
- The whole-document normalization (architecture step 6) also applies to carried-forward section bodies, so manual trailing whitespace or blank-line runs in a preserved section are normalized on the next write.
- Source text is not Markdown-escaped (architecture risk table). Adjacent text nodes with the same mark render as, for example, `**a****b**`.
- A throttled 403 without the assumed headers is reported as `authentication_failed` (architecture risk table).
- `-TimeoutSec` in PS 5.1 doesn't precisely bound DNS resolution.
- The safe-replace race window, non-guaranteed atomicity, file-system limits and read-only targets are as documented in architecture C8 and the README.
- A launch failure (for example, execution policy without `-ExecutionPolicy Bypass`, or a failed module import) exits 1 with empty stdout. That is a host failure, not a DocSync result (documented).
