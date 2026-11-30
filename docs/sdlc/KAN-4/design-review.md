# Design Review — KAN-4
**Verdict — Cycle 1: FAIL** (1 BLOCKING, 3 MAJOR, 6 MINOR; architecture rev 1 `be580f4…`). **Cycle 2: PASS** (0 BLOCKING, 0 MAJOR, 1 new MINOR; architecture rev 2 `ee91ac9…`). See "Cycle 2 — 2026-11-30" at the end.

Reviewer: quality agent, stage 3 (Mode A). Date: 2026-11-30.

Inputs (read-only; hashes re-checked with `git hash-object`, and both match `approvals.md`):
- `requirements.md`: APPROVED, `0fcca0c9025136d25be0c1b681da4071a2d5fb6f`
- `architecture.md`: APPROVED, `be580f4ce5059085bfaf12a08ea4dbebdbe6904a`. DC-1 to DC-10 are treated as accepted product decisions.

Scope: the human's review scope (coverage, PS 5.1/Pester feasibility, read-only integrations,
credentials, determinism/idempotency, partial failure and safe writes, AC extraction, error
classification including rate limiting, manual-edit overwrite risk, mock testability,
complexity).

Overall, the design is sound, traceable and proportionate. The verdict is FAIL because of one
verified PS 5.1 defect in the safe-write contract (DR-1). Fixing it takes one token, but as
specified it breaks every update of an existing document.

## Local verification evidence (VERIFIED)
All checks ran in this session on Windows PowerShell 5.1 (`powershell.exe`). No installs, no
vendor network calls and no credentials were used. The HTTP probes used a TcpListener bound to
127.0.0.1 only. Temp files were created under `%TEMP%` and removed afterwards.

| # | Check (command or snippet) | Observed result | Bears on |
|---|---|---|---|
| E1 | `$PSVersionTable`, `Get-Module -ListAvailable Pester`, `Get-Command pwsh` | PS 5.1.26100.9818 Desktop, CLR 4.0.30319.42000. Pester 3.4.0, 5.7.1 and 6.2.0. No `pwsh`. | Tech choices |
| E2 | `(Get-Command Invoke-Pester).Module.Version` (with Bypass) | `6.2.0`: autoload picks 6.2.0, so the explicit pin is necessary | Pester pin |
| E3 | `Import-Module Pester -RequiredVersion 5.7.1 -Force; New-PesterConfiguration; (Get-Command Mock).Parameters['ModuleName']; (Get-Command Should).Parameters['Invoke']` with `-ExecutionPolicy Bypass` | loaded 5.7.1; `Run.Exit` exists; `-ModuleName` True; `Should -Invoke` True | Testability |
| E4 | `Get-ExecutionPolicy -List` | All scopes `Undefined`, so the effective policy is Restricted | DR-3 |
| E5 | `powershell.exe -NoProfile -File <tmp>.ps1` without Bypass | "running scripts is disabled on this system", **exit 1**, nothing on stdout. With `-ExecutionPolicy Bypass`: runs, exit 0. Pester 5.7.1 import without Bypass also fails (`AuthorizationManager check failed`). | DR-3 |
| E6 | `Get-Command Invoke-WebRequest` parameters | `UseBasicParsing`, `MaximumRedirection` and `TimeoutSec` present; `SkipHttpErrorCheck` absent (so non-2xx throws) | C2 |
| E7 | `[WebResponseObject].GetProperty('RawContentStream')`; `BasicHtmlWebResponseObject` derives from it | True / True | C2 decoding |
| E8 | Loopback 200 response, `Content-Type: application/json` with no charset, body bytes `caf C3 A9` | `.Content` gives U+00C3,U+00A9 (mis-decoded). UTF-8 of `RawContentStream` gives U+00E9 (correct). | C2 claim confirmed |
| E9 | Loopback 429 with `Retry-After: 10` | `WebException`, Status `ProtocolError`, `Response.StatusCode` 429, `Retry-After` header readable | DR-2 |
| E10 | Loopback 403 with `X-RateLimit-Remaining: 0` | `WebException`, HTTP 403, header readable as `0` | DR-2 |
| E11 | Loopback 1 s timeout against a 4 s response | `WebException`, Status `Timeout` | C2 timeout mapping confirmed |
| E12 | Loopback 301 with `-MaximumRedirection 0` | **`InvalidOperationException`** ("Operation is not valid due to the current state of the object"). No WebException and no status code. The redirect target was never requested: the server received 5 of its 6 expected connections. | DR-5; no-forwarding claim confirmed |
| E13 | `[IO.File]::Replace($tmp,$target,$null)` | **Throws `ArgumentException: The path is not of a legal form.`** Target unchanged, temp file left behind. The same happens with `''`. | **DR-1** |
| E14 | `[IO.File]::Replace($tmp,$target,[NullString]::Value)` | Succeeds: target replaced, temp file gone | DR-1 fix |
| E15 | `Replace` onto a read-only target | `UnauthorizedAccessException`, target unchanged | Write-failure path confirmed |
| E16 | `[IO.File]::Move(tmp, existing)` | Throws "Cannot create a file when that file already exists", existing file unchanged | Absent-target path is race-safe |
| E17 | `ConvertFrom-Json` types for `30`, `2.5`, `30.0`, `1e2`, `true`, `"30"`, `null`, `3000000000` | Int32, Decimal, Decimal, Double, Boolean, String, null (property present), Int64 | C1 timeout rules feasible as specified |
| E18 | `ConvertFrom-Json` with keys `a` and `A` | Throws (duplicated keys) | Risk-table claim confirmed |
| E19 | `ConvertFrom-Json` nesting depth 99 / 150; 5 MB string | 99 OK; 150 throws `RecursionLimit exceeded`; 5 MB OK | Risk-table claim confirmed (limit about 100) |
| E20 | `[Convert]::FromBase64String` with embedded LF | Decodes correctly | GitHub README decoding |
| E21 | `ConvertTo-Json -Depth 5 -Compress` on ordered data with a 1-element `[string[]]` and `@()`; default depth on 4 levels | `"errorFields":["timeout"]`, `"empty":[]`, order kept. The default depth stringifies to `"System.Collections.Specialized.OrderedDictionary"`. | C9 claims confirmed |
| E22 | `UTF8Encoding($false,$true).GetString(0x41,0xC3,0x28)` | Throws | Q-001 strict-decode rule feasible |
| E23 | `'<!-- DOCSYNC:...' -eq '<!-- docsync:...'`; `'<!-- DocSync:x' -replace '<!-- docsync:',...` | True; replaced. PS operators are case-insensitive by default. | DR-6 |
| E24 | `git config core.autocrlf`; `.gitattributes`; `git config core.hooksPath`; `.git/hooks`; `.claude/settings.json` | `true`; only `*.sh text eol=lf`; unset; samples only; the secret scan is a Claude Code `PreToolUse` hook | DR-4, DR-8 |

## Unverified (assumption) — vendor facts not confirmable offline
None of these is confirmed. They must be checked at Review/Verification against current vendor documentation or a live read-only call by the operator:
- GitHub: `GET /repos/{o}/{r}` and `/readme` shapes (base64 `content`, `encoding`); the `X-GitHub-Api-Version: 2022-11-28` header; README 404 when absent; behaviour for READMEs over 1 MB; rate limiting signalled by 403 with `X-RateLimit-Remaining: 0` or by 429; fine-grained PAT permission names (Metadata/Contents read-only).
- Jira: REST v3 `issue/{key}?fields=...` returns `key`, `fields.summary`, `fields.status.name`, ADF `fields.description`; unknown field IDs in `fields=` are ignored; the value shape of a custom acceptance-criteria field (string or ADF); scope name `read:jira-work`.
- Confluence: REST v2 `pages/{id}?body-format=atlas_doc_format` returns `title` and `body.atlas_doc_format.value` as a JSON string; scope name `read:page:confluence`.
- Atlassian gateway URLs `https://api.atlassian.com/ex/jira/<cloudId>` and `.../ex/confluence/<cloudId>` (+ `/wiki/api/v2`), and Basic `email:token` auth with scoped tokens through the gateway.
- ADF node and mark names in the C6 table, and that KAN-4's description uses an all-bold `Acceptance criteria:` paragraph (stated by the architecture; not re-read in this stage).

## Findings

### BLOCKING
**DR-1 — BLOCKING — `[IO.File]::Replace(tmp, target, $null)` fails on PS 5.1, so no existing document can ever be updated.**
- Location: Interfaces & Contracts, C8 `Write-DocSyncFileSafely`; Decisions on Stage-1 Open Items, item 8.
- Evidence (VERIFIED, E13/E14): PowerShell converts `$null` to `""` for a .NET `string` parameter, and `File.Replace` then throws "The path is not of a legal form." Following the contract, every run that changes an existing document ends `output_write_failed` with exit 2. That breaks AC-006 (changed content is updated), AC-012 (partial update over an existing document) and AC-D7 (exit 0/1) whenever an output file already exists. The original file does stay intact (E13), so this is a correctness failure, not a data-loss one. Only first-ever writes (`File.Move`) work.
- Recommendation: Change the contract to `[IO.File]::Replace($tmp, $target, [NullString]::Value)`. Add a `SyncEngine.Tests.ps1` case that performs a real (unmocked) replace over an existing file in `TestDrive` and asserts the new bytes and that the temp file is gone.

### NON-BLOCKING — MAJOR
**DR-2 — MAJOR — Rate limiting is misclassified.**
- Location: C2 category table; Risks ("GitHub rate limiting returns 403…").
- Evidence: Per the design, a rate-limited GitHub 403 is reported as `authentication_failed` and a 429 as `api_error`. The summary category would point the operator at credentials when the real cause is throttling. VERIFIED (E9/E10): in PS 5.1, `WebException.Response` exposes both `Retry-After` and `X-RateLimit-Remaining`, so the two cases can be told apart cheaply. Vendor semantics are Unverified (assumption).
- Recommendation: Add one category, `rate_limited`. In C2, pass a boolean to `Get-DocSyncFailureCategory`: true when the status is 429, or when it is 403 with `X-RateLimit-Remaining: 0` or a `Retry-After` header. Header values are never emitted. Add 429 and 403-rate-limit cases to `Http.Tests.ps1`. No retries.

**DR-3 — MAJOR — The default execution policy on the target machine is Restricted, and the failure exit code collides with "partial".**
- Location: C10 usage; Testing Strategy (`Run-Tests.ps1`, `Cli.Process.Tests.ps1`).
- Evidence (VERIFIED, E4/E5): Without `-ExecutionPolicy Bypass`, `powershell.exe -File` refuses to run, exits **1** and writes nothing to stdout. Exit 1 means "partial success" under Q-017, so automation could misread it, and AC-D1 (one JSON document on stdout) isn't met. Pester 5.7.1 also fails to import without Bypass. The design treats Bypass as optional ("if local policy requires it"), but here it is required.
- Recommendation: Make `-ExecutionPolicy Bypass` (process-scoped, no persistent change) part of the documented usage line and the test-run command. Make it mandatory in the `Cli.Process.Tests.ps1` child-process arguments. In the README, note that exit 1 with an empty stdout is a host or launch failure, not a DocSync result.

**DR-4 — MAJOR — Byte-exact golden files will break on a fresh checkout.**
- Location: Proposed Directory Structure (`tests/fixtures/expected/`); Risks (autocrlf row).
- Evidence (VERIFIED, E24): `core.autocrlf=true`, and `.gitattributes` covers only `*.sh`. Golden Markdown files will be checked out with CRLF, while the generator emits LF. The "matches the golden file byte for byte" tests (AC-D3, AC-005, AC-D5 repeatability) then fail on any clone other than the author's working tree.
- Recommendation: Add one `.gitattributes` line, `tests/fixtures/** -text`, so fixture bytes are stored and checked out unchanged. Alternatively, have `TestHelpers.ps1` read golden files and normalize CRLF to LF before comparing.

### NON-BLOCKING — MINOR
**DR-5 — MINOR — The 3xx classification and diagnostic don't work as written.**
- Location: C2; Risks ("renamed GitHub repository (301) … diagnostic shows HTTP 301").
- Evidence (VERIFIED, E12): With `-MaximumRedirection 0`, PS 5.1 throws `InvalidOperationException` with no status code. The `StatusCode`/`WebExceptionStatus` mapping therefore can't produce `api_error`, and "HTTP 301" can't be shown. The security property (the redirect is never followed) does hold.
- Recommendation: In C2, map an `InvalidOperationException` from `Invoke-WebRequest` to `api_error` with the diagnostic `redirect not followed`. Correct the risk-table text. Add an `Http.Tests.ps1` case that mocks this exception.

**DR-6 — MINOR — Case-sensitivity of marker matching is unspecified.**
- Location: C6 `Protect-DocSyncMarker`; C7 validity rules 2–4.
- Evidence (VERIFIED, E23): PS `-eq`, `-like` and `-replace` are case-insensitive, while .NET `Replace`/`StartsWith` are case-sensitive. Suppose an implementation protects case-sensitively but parses case-insensitively. A source line such as `<!-- DOCSYNC:section jira:end -->` would then forge a marker. The next run would see the document as invalid and refuse it (exit 3) until someone fixes it by hand.
- Recommendation: State in the contract that both protection and rule-4 detection are case-insensitive. Add a converter or builder test with a mixed-case marker in the source content.

**DR-7 — MINOR — Manual-edit overwrite and pre-check-to-write race.**
- Location: C8 run steps 2 and 7; Risks (concurrency and outside-marker rows).
- Evidence (reasoning): `Replace` overwrites whatever is at the target at write time. A file swapped in after the pre-check, even one that isn't a DocSync document, would be overwritten, which is against the intent of AC-D8. Edits inside a source section are also silently replaced on that source's next success, but only edits outside the markers are documented.
- Recommendation: Immediately before the write, re-read the target and require its bytes to equal `Existing.Bytes`, or require it still to be absent. Otherwise end with `output_write_failed` (exit 2, DC-5). In the README, state that DocSync owns the whole file, including section contents.

**DR-8 — MINOR — The "pre-commit hook" claim is inaccurate.**
- Location: Security Considerations ("Committed files").
- Evidence (VERIFIED, E24): `check-staged-secrets.sh` is a Claude Code `PreToolUse` hook. It doesn't run on human `git commit`, because no git hook is installed and `core.hooksPath` is unset.
- Recommendation: Correct the wording. Have Verification (stage 7) also scan the diff for the sentinel and credential patterns (AC-008).

**DR-9 — MINOR — The bold-label rule misses common variants.**
- Location: C6 AC-D10 label rule (DC-2).
- Evidence (reasoning): `**Acceptance criteria**:` has a colon outside the bold, so not all text nodes are strong, and it isn't recognised. The result silently falls back to `Not Available`.
- Recommendation: Within DC-2, treat text nodes that hold only whitespace or `:` as ignorable when checking "all strong". Add one test for this variant.

**DR-10 — MINOR — The "no log file" part of AC-D1 isn't asserted.**
- Location: Testing Strategy, integration table.
- Recommendation: In integration scenario 11, assert that after the run, the output directory and config directory hold only the expected files, with no `*.log` and no leftover `*.tmp`.

## Coverage
Status reflects the design as written. Rows marked *Partial* are partial only because of DR-1 and become Covered once it is fixed.

| Item | Component(s) | Status |
|---|---|---|
| FR-001 Configuration | C1, C10 | Covered |
| FR-002 GitHub | C2, C3 | Covered |
| FR-003 Jira | C2, C4, C6, C7 | Covered (DR-9 minor) |
| FR-004 Confluence | C2, C5, C6 | Covered |
| FR-005 Markdown | C6, C7 | Covered |
| FR-006 Repeatable sync | C7, C8 | **Partial** (DR-1) |
| FR-007 Graceful failure | C2–C5, C8 | Covered (DR-2, DR-5) |
| FR-008 Summary | C9, C10 | Covered |
| NFR-001 Credentials | C1, C2–C5, C9 | Covered (G-1 scopes are assumptions; DR-8) |
| NFR-002 Maintainability | C1–C10 split | Covered |
| NFR-003 Testability | C2 seam, pure C6/C7, Pester 5.7.1 | Covered (DR-3, DR-4) |
| NFR-004 Determinism | C6, C7, C8 | Covered (DR-4 affects tests only) |
| AC-001 | C3–C5, C7, C8 | Covered |
| AC-002 | C3–C5, C7 | Covered |
| AC-003 | C2–C5, C8, C9 | Covered |
| AC-004 | C8, C9 | Covered |
| AC-005 | C7, C8 (no write when bytes are equal) | Covered |
| AC-006 | C7, C8 | **Partial** (DR-1) |
| AC-007 | Test suite | Covered |
| AC-008 | C1–C5, C9, tests | Covered (DR-8) |
| AC-009 | C3 | Covered |
| AC-010 | C5 | Covered |
| AC-011 | Component split | Covered |
| AC-012 | C7, C8, C9 | **Partial** (DR-1, when an existing document is present) |
| AC-013 | C1 | Covered |
| AC-014 | C4, C7 | Covered |
| AC-015 | C9 | Covered |
| AC-D1 | C9, C10 | Covered (DR-3, DR-10) |
| AC-D2 | C10 | Covered (DR-3) |
| AC-D3 | C6, C7 | Covered |
| AC-D4 | C1, example config | Covered |
| AC-D5 | Test infrastructure | Covered (DR-4) |
| AC-D6 | C1, C8, C9 | Covered |
| AC-D7 | C9 | **Partial** (DR-1: exit 2 instead of 0/1 when updating an existing file) |
| AC-D8 | C7, C8 | Covered (DR-7) |
| AC-D9 | C6, C7 | Covered |
| AC-D10 | C6, C7 | Covered (DR-9) |
| AC-D11 | C1, C3–C5, C8 | Covered |

## Topic notes (human review scope)
- **PS 5.1 / Pester feasibility:** Every claim checked held (E1–E3, E6–E11, E15–E22), except `Replace` with `$null` (DR-1), the 3xx exception type (DR-5) and the assumption that Bypass is optional (DR-3).
- **Read-only integrations:** GET-only through one seam, no redirects followed (E12), `https`-only base URLs. Endpoint shapes are Unverified (assumption).
- **Credentials:** Environment variables only, per-source isolation, fixed-template diagnostics, sentinel tests. Sound. Scope names are Unverified (assumption).
- **Determinism and idempotency:** The byte rules, skip-write-on-equal and verbatim carry-forward are sound and idempotent under re-normalization. Golden-file portability: DR-4.
- **Partial failure and safe updates:** The merge table is correct. All-failed, refusal and config-failure runs never write. Write-failure keeps the original intact (E15/E16). Defects: DR-1 and DR-7.
- **Acceptance-criteria extraction:** The structural ADF rule is deterministic and covers KAN-4's stated form. Variant: DR-9.
- **Error classification:** Timeout, 401/404 and network errors are correct. Rate limiting: DR-2. Redirects: DR-5.
- **Complexity:** Proportionate. The ten small files map directly to NFR-002/AC-011, and the ADF converter is the only substantial piece; it replaces two HTML/wiki parsers. There are no classes, DI, retries or third-party modules. No simplification is required. Merging C9 into C10 would be an optional cosmetic change.

## Required for PASS
Revise `architecture.md` for DR-1 (re-approval needed). DR-2 to DR-4 are strongly recommended in the same revision. The MINOR findings may be handled during implementation.

---

## Cycle 2 — 2026-11-30
**Verdict: PASS.** There are no BLOCKING and no MAJOR findings. One new MINOR finding (DR-11) is handed to implementation.

Inputs (re-checked with `git hash-object`; they match `approvals.md`):
- `requirements.md` `0fcca0c9025136d25be0c1b681da4071a2d5fb6f`
- `architecture.md` revision 2 `ee91ac9e13854b200ced8875215e460b1bfcc22a`, APPROVED. The approval includes the revised DC-2 and DC-5, `rate_limited`, and the DR-1–DR-10 corrections.

Method: a focused re-review of the sections listed in the rev-2 Revision History and of the directly affected requirements. Cycle-1 evidence E1–E24 is reused by reference; all of it is still valid, since the environment is unchanged and no source code exists yet. New checks (N1–N4) were run only where a correction depends on behaviour cycle 1 didn't evidence.

### New local checks (VERIFIED)
All ran on Windows PowerShell 5.1 with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File %TEMP%\dr2-kan4\c2.ps1`, or with git in a throwaway repo under `%TEMP%\dr2-kan4\repo`. There were no network calls and no installs, and the project repo was not touched. `%TEMP%\dr2-kan4` was deleted afterwards and confirmed absent.

| # | Check | Observed result | Bears on |
|---|---|---|---|
| N1 | `[System.Net.WebException].BaseType`; `[WebException]::new('x',Timeout) -is [InvalidOperationException]` | `System.InvalidOperationException`; `True` | DR-5, DR-11 |
| N2 | Typed `catch [System.Net.WebException] {…} catch [InvalidOperationException] {…}` with a thrown timeout `WebException` and a thrown `InvalidOperationException` | timeout goes to the WebException handler; the IOE goes to the IOE handler (`api_error`) | DR-5 |
| N2b | The reverse typed order (`catch [InvalidOperationException]` before `catch [System.Net.WebException]`) | **Parse error** `ExceptionTypeAlreadyCaught`: "Exception type System.Net.WebException is already handled by a previous handler." (script exit 1) | DR-11 |
| N2c | A single `catch`, testing `$_.Exception -is [InvalidOperationException]` before `-is [System.Net.WebException]`, given a timeout `WebException` | Takes the **IOE branch, giving `api_error`** (a timeout would be misclassified) | DR-11 |
| N3 | `-replace '(?i)(<!--\s*docsync):', '$1\:'` on `<!-- docsync:section jira:end -->`, `<!-- DOCSYNC:section jira:end -->`, `<!--  DocSync:x`, `<!--docsync:document v1 -->`, then `-match '(?i)^<!--\s*docsync:'` | Each becomes `…docsync\:…` with its case kept; the rule-4 match after protection is `False` for all four | DR-6 |
| N3b | `'<!-- DOCSYNC:section jira:end -->' -ceq '<!-- docsync:section jira:end -->'`; the same line `-match` the rule-4 pattern | `False`; `True` (it is detected as a look-alike, so the document is invalid rather than mis-parsed) | DR-6 |
| N4 | Temp repo: `core.autocrlf=true`, `.gitattributes` = `*.sh text eol=lf` + `tests/fixtures/** -text`; commit LF files `tests/fixtures/expected/a.md` and control `other/b.md`; delete both; `git checkout -- .`; count CR bytes | `git check-attr text`: fixture `unset`, control `unspecified`. After checkout, CR bytes: **fixture 0**, control 3. | DR-4 (fix works; also re-confirms the original defect) |

### DR-1 to DR-10 closure
| ID | Cycle-1 severity | Status | Evidence |
|---|---|---|---|
| DR-1 | BLOCKING | **Closed** | C8 step 3 uses `[IO.File]::Replace($tmp,$target,[NullString]::Value)`, explicitly forbids `$null`, and cites E13/E14. A real, unmocked replace test was added (`SyncEngine.Tests.ps1`, integration 6 and 7). Fix verified by E14. |
| DR-2 | MAJOR | **Closed** | The C2 table puts `rate_limited` above 401/403: 429, or 403 with `X-RateLimit-Remaining: 0` or `Retry-After`. Header values are compared only, never emitted. No retry. Header readability verified (E9, E10); vendor header semantics remain an assumption. `Http.Tests`, `Output.Tests` and integration 3 cover it. The category stays within AC-003/AC-012/AC-015/AC-D11 (no exit-code change). |
| DR-3 | MAJOR | **Closed** | `-ExecutionPolicy Bypass` (process-scoped, never `Set-ExecutionPolicy`) is in the CLI usage, the runner command and the mandatory child arguments of `Cli.Process.Tests.ps1`. The process tests assert non-empty JSON on stdout. The README covers the launch-failure exit 1 and the Group Policy limitation. Consistent with E4/E5. |
| DR-4 | MAJOR | **Closed** | Documented implementation task: `.gitattributes` gets `tests/fixtures/** -text`, and golden files are authored with LF and no BOM. The mechanism was verified by N4. |
| DR-5 | MINOR | **Closed** (see DR-11) | An `InvalidOperationException` from `Invoke-WebRequest` maps to `api_error`, `Detail='redirect_not_followed'`, status `$null`, and the diagnostic text was made accurate. Consistent with E12. A mocked test was added. |
| DR-6 | MINOR | **Closed** | Protection is `(?i)(<!--\s*docsync):` → `$1\:`. Rule 4 detects `(?i)^<!--\s*docsync:`; real markers use `-ceq`. Verified by N3/N3b. Mixed-case tests were added for both the converter and the parser. |
| DR-7 | MINOR | **Closed** | A write-time guard (`ExpectedBytes` equal, or target still absent) leads to `output_write_failed`, exit 2, with DC-5 extended and approved. The temp file is kept only when the target has disappeared. The remaining race window, the lack of an atomicity guarantee (an assumption), the file-system limits and the manual-edit ownership are stated, and there is a README task. Guard tests were added. |
| DR-8 | MINOR | **Closed** | The hook is described accurately as a Claude Code `PreToolUse` hook, with its gaps listed (human, IDE, GUI and GitHub MCP commits). A stage-7 full-diff scan was added. Consistent with E24. |
| DR-9 | MINOR | **Closed** | The "all strong" test ignores text nodes that are only whitespace or `:`, so `**Acceptance criteria**:` matches. It is strictly a widening, since every label matched before still matches. The same rule applies to the section-end test. A test was added. DC-2 was re-approved. |
| DR-10 | MINOR | **Closed** | Integration 11 asserts that the output and config directories contain no `*.log` and no leftover `*.tmp`. |

### New findings
**DR-11 — NON-BLOCKING (MINOR) — The C2 exception dispatch must test `WebException` before `InvalidOperationException`.**
- Location: architecture.md, C2 "Exception handling (DR-2, DR-5)"; the C2 category table, row "…or an `InvalidOperationException` (refused redirect, E12)".
- Evidence (VERIFIED, N1/N2c): `WebException` derives from `InvalidOperationException`. The contract text "An `InvalidOperationException` thrown by `Invoke-WebRequest` is mapped to `api_error`" is literally true of every timeout, 401, 404 and 429 as well. If the implementation uses a single `catch` with the `-is [InvalidOperationException]` test first, all of those become `api_error`. That would misreport categories (AC-003, AC-012, AC-015), though exit codes would not change. Mitigations already present: the reverse typed-`catch` order is a parse error (N2b), and the planned mocked-timeout test in `Http.Tests.ps1` would detect the misordering.
- Recommendation (implementation-level; no architecture change): read the rule as "an `InvalidOperationException` that is **not** a `WebException`". Implement it with typed `catch [System.Net.WebException]` first, then `catch [InvalidOperationException]` (N2). Make sure `Http.Tests.ps1` routes the timeout `WebException` through the mocked `Invoke-WebRequest` path and not only through the pure mapper. The developer can apply this without re-approval because it implements the approved intent.

No other new issues were found in the revised sections.

### Affected requirement coverage (re-checked)
Rows not listed keep their cycle-1 status (Covered).

| Item | Cycle 1 | Cycle 2 | Basis |
|---|---|---|---|
| FR-006 | Partial (DR-1) | **Covered** | DR-1 closed; guarded replace; real-replace tests |
| AC-006 | Partial (DR-1) | **Covered** | Integration 6 runs over an existing file with a real replace, giving exit 0 |
| AC-012 | Partial (DR-1) | **Covered** | Integration 7 runs over an existing document; failed section kept verbatim, giving exit 1 |
| AC-D7 | Partial (DR-1) | **Covered** | 0/1/2 are reachable when updating an existing file. DC-5 (exit 2 on write failure or target change) is human-approved. |
| FR-007, AC-003, AC-015 | Covered | Covered | `rate_limited` and refused-redirect `api_error` are both sanitized categories with no exit-code change; DR-11 is a minor implementation guard |
| AC-D8 | Covered | Covered (strengthened) | The write-time guard narrows the post-pre-check swap; the residual race is documented and out of scope (A-2) |
| AC-D10 / FR-003 | Covered | Covered | DC-2 widened and re-approved; no previously matched label is lost |
| AC-D1, AC-D2, AC-D5 | Covered | Covered | DR-3, DR-4 and DR-10 test and runner corrections |
| AC-008 / NFR-001 | Covered | Covered | DR-8 wording corrected, plus the stage-7 diff scan; G-1 scopes remain assumptions |

Consistency: all FR-001–FR-008, NFR-001–NFR-004, AC-001–AC-015 and AC-D1–AC-D11 remain mapped in the rev-2 traceability table. No requirement ID, approved exit code or AC text was changed, and requirements.md is unchanged (hash re-checked). **Coverage: 38/38 Covered.**

### Proportionality
Still minimal and proportionate. Revision 2 adds no components, files, dependencies, classes, retries or exit codes. The changes are one enum value (`rate_limited`), one guard step plus one parameter (`-ExpectedBytes`) in an existing function, a `Detail` field on C2 failures, one `.gitattributes` line, and documentation and test additions. Every one traces to a cycle-1 finding. Nothing was over-built: the residual risks (the race window, `Replace` atomicity) are documented rather than mitigated with locking or extra machinery, which suits a single manual-run tool.

### Verified facts vs unverified assumptions
- **VERIFIED locally (stage 3):** E1–E24 (cycle 1) and N1–N4 (cycle 2). These cover PS 5.1/Pester behaviour, execution policy, `Invoke-WebRequest` status, header, timeout and redirect behaviour, UTF-8 decoding, `File.Replace`/`Move` semantics, JSON type and limit behaviour, marker regexes, exception-type hierarchy and dispatch, and git `-text` with autocrlf.
- **Unverified (assumption), carried to stage 6 (code review) and stage 7 (verification).** Confirm each against current vendor documentation or an operator's live read-only call. Do not treat them as confirmed because mocked tests pass.
  1. GitHub `GET /repos/{o}/{r}` and `/readme` response shapes (base64 `content`, `encoding`); `X-GitHub-Api-Version: 2022-11-28`; README 404 when absent; README size limits.
  2. GitHub rate limiting signalled by 429, or 403 with `X-RateLimit-Remaining: 0` / `Retry-After`; Atlassian rate limiting by 429 with `Retry-After`.
  3. GitHub fine-grained PAT permission names (Metadata and Contents, read-only).
  4. Jira REST v3 `issue/{key}?fields=…`: `key`, `fields.summary`, `fields.status.name`, ADF `fields.description`; unknown field IDs ignored; custom-field value shape (string or ADF).
  5. Confluence REST v2 `pages/{id}?body-format=atlas_doc_format`: `title`, with `body.atlas_doc_format.value` as a JSON string.
  6. Atlassian scope names `read:jira-work` and `read:page:confluence`; the gateway URLs `https://api.atlassian.com/ex/jira/<cloudId>` and `…/ex/confluence/<cloudId>` (+ `/wiki/api/v2`); Basic `email:token` with scoped tokens through the gateway.
  7. ADF node and mark names in the C6 mapping table; the exact ADF shape of KAN-4's `Acceptance criteria:` label.
  8. TLS 1.2 negotiation with the vendor endpoints.
  9. `[IO.File]::Replace` atomicity and its rare partial-failure states (only E13–E15 are verified).

### Cycle 2 verdict
**PASS.** DR-1 to DR-10 are closed, there are no BLOCKING or MAJOR findings, and coverage is 38/38. DR-11 (MINOR) is for the developer-agent to apply during implementation and for stage 6 to check.
