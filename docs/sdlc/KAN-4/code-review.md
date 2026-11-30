# Code Review — KAN-4 (DocSync)
Stage 6 (Code Review, Mode B), quality-agent, 2026-11-30. Branch `feature/KAN-4-docsync` (all changes uncommitted).

**Verdict: Cycle 2 (final) PASS.** 0 BLOCKING, 0 MAJOR. CR-1 and CR-2 are CLOSED. Open: MINOR CR-3, CR-4 and CR-5 (deferred to Stage 8) and CR-6 (documented limitation). See "Cycle 2 — 2026-11-30".
**Cycle 1: PASS.** 0 BLOCKING, 1 MAJOR (CR-1), 4 MINOR (CR-2 to CR-5).

CR-1 is a verified bypass of the DR-6 marker-forgery safeguard. It is rated MAJOR, not BLOCKING, for these reasons:
- It fails closed. The next run refuses the file with exit 3, and no data is lost or overwritten.
- No credential is exposed.
- It needs deliberate injection of an invisible character (U+FEFF) into source content.
- The same class of defect (DR-6) was rated MINOR at design review.

A stricter reading is possible: for that input it breaks FR-006/AC-006 (later updates are refused), and that reading would make it BLOCKING. The human decides. I recommend fixing it before Stage 7, because the fix is one line.

## Inputs (hashes re-checked with `git hash-object`; all match approvals.md)
| Artifact | Hash |
|---|---|
| requirements.md | 0fcca0c9025136d25be0c1b681da4071a2d5fb6f |
| architecture.md (rev 2) | ee91ac9e13854b200ced8875215e460b1bfcc22a |
| design-review.md (cycle 2) | b8fbb9d40c14b985b039916a7ec2586ef9de357b |
| impl-plan.md | b589762db130cecfd64b927cc6c12abf93aee575 |
| implementation-summary.md | 506e76e48c5bb6c7312c13d69aff08fa1ac87110 |
| Code change-set fingerprint (approvals.md method) | 68f1ec3ccf2f1cf95123cf10d30a82c5387a6e3c (matches the Stage 5 approval: the reviewed code is the approved code) |

Reviewed: `src/Sync-Documentation.ps1`, `src/DocSync/*.ps1|psm1` (11 files), `docsync.config.example.json`, the `README.md` and `.gitattributes` diffs (`git diff`, `git status`). I read every file in full. No application code, framework file or approved artifact was modified.

## Findings
| ID | Severity | Location | Evidence | Minimal fix | Affects |
|---|---|---|---|---|---|
| CR-1 | **MAJOR** | `src/DocSync/MarkdownConverter.ps1:442-446` (`Protect-DocSyncMarker`), used before normalization at `DocumentBuilder.ps1:26-27` and `:34`; normalization strips U+FEFF at `MarkdownConverter.ps1:396`, and again over the whole document at `DocumentBuilder.ps1:180` | Protection runs **before** normalization. `\s` does not match U+FEFF, so `<!-- <U+FEFF>docsync:section jira:begin -->` is not neutralized. Normalization then deletes the U+FEFF, which leaves an exact, real marker line in DocSync's own output. Check K5: both the GitHub-description vector and the Confluence ADF-paragraph vector produced 2 copies of the real marker line, and `ConvertFrom-DocSyncDocument` on DocSync's own output returned `IsValid=False`. The control case without U+FEFF stayed valid. Consequence: on the next run `Read-ExistingOutput` returns `invalid` and the run exits 3 with `output_refused` (`SyncEngine.ps1:139-142`). Every later sync is refused until a human deletes the file. (The README path is not affected: it is normalized before protection, `DocumentBuilder.ps1:82`.) | In `Protect-DocSyncMarker`, remove U+FEFF before the replace: `return (($Text -replace [string][char]0xFEFF, '') -replace '(?i)(<!--\s*docsync):', '$1\:')`. Optional hardening: in `ConvertFrom-DocSyncDocument`, remove U+FEFF before the rule 2–4 line checks, so a hand-edited carried-forward section can't turn into a marker after normalization. Stage 7: add a regression test to Q6/Q7 (U+FEFF inside a marker look-alike in a GitHub description and in an ADF paragraph; the generated document must parse as valid). | DR-6; FR-006, AC-005, AC-006 (for such input); architecture "Content as data" |
| CR-2 | MINOR | `src/DocSync/DocumentBuilder.ps1:54-56` | A **string** value from the Jira acceptance-criteria field goes through `Format-DocSyncBlock` only. Its ATX headings are not demoted, so a `# X` in the field would add an H1 inside the Jira section. Architecture (Generated document format): "Every heading in converted content … is demoted by 3 levels". ADF field values are demoted (`HeadingOffset 3`). | Use `Format-DocSyncBlock -Markdown (Step-MarkdownHeading -Text (ConvertTo-NormalizedMarkdown -Text $fieldValue) -Offset 3)`, the same chain as the README at `:82-83`. | FR-005, NFR-004 (structure); AC-D10 is unaffected |
| CR-3 | MINOR | `README.md:157-166` | Per the vendor doc check (U6), `read:jira-work` is a **classic** scope and `read:page:confluence` is a **granular** scope. The README presents both only as "scoped token" scopes, without the scope type. Architecture §Security does say "classic `read:jira-work`". The README also doesn't say that API tokens expire after 1 year by default. | Stage 8 documentation correction: label each scope's type and add the expiry note. Keep the "unverified" wording only for items that are still UNVERIFIED (see the U1–U9 table). | NFR-001 / G-1 (documentation) |
| CR-4 | MINOR | `README.md:186-189` and `:206-212` (limitations); code `GitHubClient.ps1:32-36`, `Http.ps1:13-22` | Two accepted behaviours are documented in architecture but not in the README. (a) A README over 1 MB (GitHub returns `encoding: "none"`, U1) makes the **whole GitHub source** fail with `invalid_response`, as the approved §Source requests says, so description and branch are lost for that run. (b) A GitHub secondary-limit 403 that has no `Retry-After` and has `X-RateLimit-Remaining` ≠ 0 (U2) is reported as `authentication_failed`. Architecture Risks already accepts (b). Both stay within AC-003: the failure is still reported with a sanitized category. | Stage 8 documentation correction: add both items to the README's limitations. No code change is required under the approved design. Optionally, a later change could treat `encoding: none` as README `Not Available`, but that is a design change and needs approval. | FR-002, FR-007, AC-003 (documentation only) |
| CR-5 | MINOR | `README.md:100-103` | The "Status" section still says "Documentation Sync application hasn't been implemented yet." This doesn't block anything functionally. | Stage 8 documentation correction: update the Status section. | Documentation accuracy |

No other defects were found. No cosmetic or style items are recorded.

## DR-1 to DR-11 compliance
| DR | Required | Evidence (file:line) | Status |
|---|---|---|---|
| DR-1 | `Replace` with `[NullString]::Value`, never `$null` | `SyncEngine.ps1:95`; `Move` for an absent target at `:91`. Developer S10: a replace over an existing file wrote the new bytes and left 0 `.tmp` files. K6: the work directory afterwards held only `docsync.config.json` and `out.md`. | Compliant |
| DR-2 | `rate_limited` ahead of 401/403; header values compared, never emitted | `Http.ps1:6-24` (pure helper), `:64-70` (only two header names are read, used only for the boolean), `:34`; template `Output.ps1:55-61` | Compliant (see U2 for the vendor nuance and CR-4) |
| DR-3 | Process-scoped Bypass, no `Set-ExecutionPolicy` | `Sync-Documentation.ps1:3`; `README.md` Run section; grep found no `Set-ExecutionPolicy` in `src/` | Compliant |
| DR-4 | `tests/fixtures/** -text` | `.gitattributes:4` (the `*.sh` line is kept). Developer S11: `text: unset` | Compliant |
| DR-5 | IOE maps to `api_error`, `redirect_not_followed`, null status, accurate text | `Http.ps1:76-78`; `Output.ps1:56-58`. K3 confirms. | Compliant |
| DR-6 | Case-insensitive, whitespace-tolerant protection; rule-4 detection; real markers `-ceq` | `MarkdownConverter.ps1:445`; `DocumentBuilder.ps1:204, 215 (List.Contains is ordinal), 219, 225` | **Partial: CR-1** (U+FEFF bypass) |
| DR-7 | Guard re-check, `target_changed`, temp-retention rule | `SyncEngine.ps1:64-81`, `:99-114`; `Invoke-DocSync` `:186-190` maps to `output_write_failed` (exit 2, `Output.ps1:28`); README `:206-212` | Compliant (D8 assessed below) |
| DR-8 | Accurate hook description; Stage-7 diff scan | Design- and verification-level; no code is involved. The diff scan is Stage 7 (Q12). My credential-pattern grep of the reviewed files returned 0 hits. | N/A for code; diff scan pending in Stage 7 |
| DR-9 | Whitespace-only and colon-only nodes ignorable in the "all strong" test and the end test | `MarkdownConverter.ps1:299`, `:337-338`, `:354-355`. K6: `**Acceptance criteria**` followed by a plain `:` node was recognized and rendered `- AC one`. | Compliant |
| DR-10 | No `*.log`, no leftover `*.tmp` | No log writer exists (grep found no `Out-File`, `Set-Content`, `Add-Content` or `Write-Host`). K6 directory listing was clean. The test is Stage 7. | Compliant (code side) |
| DR-11 | Typed `catch [WebException]` **before** `catch [InvalidOperationException]` | `Http.ps1:60` then `:76`. The AST check (K2) lists catch #1 `System.Net.WebException` (line 60) and catch #2 `System.InvalidOperationException` (line 76). There is a single `Invoke-WebRequest` call site, and no `-is [InvalidOperationException]` test. K3: a timeout `WebException` maps to `timeout` and a DNS `WebException` maps to `network_error`; a bare IOE maps to `api_error`/`redirect_not_followed` with a null status. | **Compliant (verified)** |

Summary: 9 compliant, 1 partial (DR-6, by CR-1), 1 not applicable to code (DR-8).

## Deviation assessment (implementation-summary.md D1–D14)
| # | Assessment | Notes |
|---|---|---|
| D1 `\z` anchors + `-cmatch` | Accept | Stricter than `$`, and matches the approved patterns exactly. A lowercase Jira key (`kan-4`) is now rejected, which fits the architecture's `[A-Z]` class (`Config.ps1:72-100`). |
| D2 Reject whitespace / `?` / `#` | Accept | Same intent as "no query or fragment" (`Config.ps1:30`). |
| D3 `-Result` on `Invoke-DocSync` | Accept | Implements the C10 rule "sources keep whatever state they reached" (`SyncEngine.ps1:122-125`, `Cli.ps1:17`). |
| D4 `-Bytes` parameter set | Accept | Needed for Q-001 rule 1. K4 shows invalid UTF-8 returns `IsValid=False` without throwing (`DocumentBuilder.ps1:190-198`). |
| D5 Uniform return shape | Accept | The `Not Available` literal is unchanged. |
| D6 DC-9 diagnostic in the client | Accept | Keeps C7 pure, which the architecture requires. The diagnostic names only the field ID (`JiraClient.ps1:52-56`). |
| D7 `FieldConfigured` derivation | Accept | Behaviour is identical under Q-015 (`DocumentBuilder.ps1:113`). |
| D8 Temp deleted on `Move` failure | Accept | Strictly, C8 step 4 says "keep the temp file if the target no longer exists". In the absent-target case there was never an original, so nothing that existed is lost. The 1176 Replace case still keeps the temp file (`SyncEngine.ps1:103-104`). |
| D9 Helpers in Output.ps1 | Accept | No new component. C9 already owns stderr. |
| D10 Exception **type name** in diagnostics | Accept | No message, URL or value is emitted (`Cli.ps1:22`, `SyncEngine.ps1:100,157`). No credential exposure. |
| D11 Empty path gives `errorFields:["configFile"]` | Accept | Consistent with C1. |
| D12 No test skeleton | Accept | Q1/Q2 belong to Stage 7 by plan. |
| D13 Example `jiraAcceptanceCriteriaField: null` | Accept | Better aligned with Q-006 (no universal field ID). |
| D14 U+FEFF strip before JSON parse; `ValidateRange(1,300)` | Accept | Unrelated to CR-1, which concerns marker text, not JSON decoding. |

No deviation conflicts with an approved requirement or with the architecture.

## Requirement and AC coverage (code)
| ID | Implementing code | Status |
|---|---|---|
| FR-001 | `Config.ps1:39-153`, `Cli.ps1`, `Sync-Documentation.ps1`, example config | Implemented |
| FR-002 | `GitHubClient.ps1:5-61` | Implemented |
| FR-003 | `JiraClient.ps1:5-67`, `DocumentBuilder.ps1:45-75`, `MarkdownConverter.ps1:318-361` | Implemented |
| FR-004 | `ConfluenceClient.ps1:5-49` | Implemented |
| FR-005 | `MarkdownConverter.ps1`, `DocumentBuilder.ps1:77-181` | Implemented (CR-2 minor) |
| FR-006 | `SyncEngine.ps1:14-55, 57-115, 177-192`, `DocumentBuilder.ps1:184-240` | Implemented; edge-case defect CR-1 |
| FR-007 | `Http.ps1`, clients, `SyncEngine.ps1:146-174` | Implemented |
| FR-008 | `Output.ps1`, `Cli.ps1` | Implemented |
| NFR-001 | env-only credentials `Config.ps1:157-163`; headers built locally in the clients; fixed templates | Implemented (G-1 scopes are an operator matter, see U3/U6) |
| NFR-002 | One file per C1–C10; the loader has no logic | Implemented |
| NFR-003 | Single seam `Invoke-DocSyncHttp` (K2: 1 call site); C6/C7 pure | Implemented |
| NFR-004 | Fixed order, LF, no BOM, byte compare. K6: two runs byte-identical, 0 CR, no BOM, a single trailing LF | Implemented |
| AC-001 | Merge + `New-DocSyncDocument` (K6: three sections) | Implemented |
| AC-002 | `Format-DocSyncSingleLine/Block`; README 404 at `GitHubClient.ps1:44` | Implemented |
| AC-003 | `Http.ps1` categories; per-source isolation | Implemented |
| AC-004 | `SyncEngine.ps1:171-174` (developer S6: no file created) | Implemented |
| AC-005 | Identical-bytes skip `SyncEngine.ps1:182-184` (K6: `outputUpdated:false`) | Implemented; CR-1 edge case |
| AC-006 | `Write-DocSyncFileSafely` | Implemented; CR-1 edge case |
| AC-007 | Test suite | **Deferred to Stage 7 by plan** (not a code defect) |
| AC-008 | No credentials in records, results, diagnostics or the example config (K6: no sentinel leak) | Implemented |
| AC-009 | `GitHubClient.ps1:49-58` | Implemented |
| AC-010 | `ConfluenceClient.ps1:25-48` | Implemented |
| AC-011 | Component split; the clients don't call C6/C7 | Implemented |
| AC-012 | `Merge-DocSyncSections` `SyncEngine.ps1:31-55` | Implemented |
| AC-013 | `Config.ps1` (default 30 at `:127`); stop before HTTP at `SyncEngine.ps1:128-134` | Implemented |
| AC-014 | `JiraClient.ps1:35-43`, `New-JiraSectionBody` | Implemented |
| AC-015 | `Output.ps1:66-93` | Implemented |
| AC-D1 | Sole writers `Output.ps1:7-17`; a single stdout write `Cli.ps1:27` | Implemented |
| AC-D2 | `Sync-Documentation.ps1` (non-Mandatory parameter, `exit`) | Implemented |
| AC-D3 | No clock or random values in content (grep found no `Get-Date`; `GetRandomFileName` is used only for the temp name) | Implemented |
| AC-D4 | Example config; no credential keys read | Implemented |
| AC-D5 | Test suite | **Deferred to Stage 7 by plan** |
| AC-D6 | `Config.ps1:126-137`; exit 3 | Implemented |
| AC-D7 | `Output.ps1:19-32`, `SyncEngine.ps1:195` | Implemented |
| AC-D8 | Pre-check refusal `SyncEngine.ps1:138-143`; DR-7 guard | Implemented |
| AC-D9 | `MarkdownConverter.ps1:176-255`, omission note `DocumentBuilder.ps1:131,154` (K6: note present for a mention) | Implemented |
| AC-D10 | `Select-JiraAcceptanceCriteria`, `Get-AdfLabelledSection` | Implemented |
| AC-D11 | Credential checks first in each client (`GitHubClient.ps1:9-10`, `JiraClient.ps1:9-13`, `ConfluenceClient.ps1:9-13`) | Implemented |

**Counts (38 IDs):** 36 implemented (FR-006, AC-005 and AC-006 carry the CR-1 edge case; FR-005 carries CR-2 minor), 0 partial, 0 missing, 2 deferred to Stage 7 by plan (AC-007, AC-D5).

## Security review
| Area | Result | Evidence |
|---|---|---|
| Credentials only from the environment | Pass | `Config.ps1:157-163`; the config reader has no credential keys; the example config holds only placeholders |
| No credentials stored or emitted | Pass | Headers are built locally (`GitHubClient.ps1:13-17`, `JiraClient.ps1:16-17`, `ConfluenceClient.ps1:16-17`). Results and records hold no header data. K6 sentinel scan of stdout, stderr and the generated file: no leak. |
| stdout/stderr leakage | Pass | Only fixed templates, category names, HTTP status, field and key names, and exception **type** names. No messages, URLs or bodies. |
| Read-only GET | Pass | One `Invoke-WebRequest` call site, `-Method Get` (`Http.ps1:58`). No `Invoke-RestMethod`, no other verbs (grep). |
| Redirects | Pass | `-MaximumRedirection 0` (`Http.ps1:58`) |
| URL validation / injection | Pass | https-only; user-info, query, fragment and whitespace rejected (`Config.ps1:26-37`). Every path segment comes from a regex-validated identifier (owner, repo, issue key, numeric page ID, field ID), so there is no path traversal or query injection into URLs. |
| TLS | Pass | `-bor Tls12` (`Http.ps1:52`); no certificate-validation override (grep). Loopback check: `SecurityProtocol` afterwards was `Tls12`. |
| Content as data | **Finding CR-1** | Marker forgery is possible through U+FEFF. No `Invoke-Expression` (grep). |
| Secrets in application files | Pass | A grep for token, PAT, private-key, password and email patterns across `src/**`, the example config, `README.md` and `.gitattributes` returned 0 hits. The README contains only placeholders (`<cloudId>`, `example.atlassian.net`). |

## Error classification and exit codes
`Get-DocSyncFailureCategory` (`Http.ps1:27-43`) follows the C2 table in order:
1. `rate_limited`
2. 401/403 → `authentication_failed`
3. 404 → `not_found`
4. other status → `api_error`
5. `Timeout` → `timeout`
6. other `WebExceptionStatus` → `network_error`

Non-JSON gives `invalid_response` (`:81-88`). An unexpected exception gives `unexpected_error` (`SyncEngine.ps1:156-159`). The exit map at `Output.ps1:19-32` equals the C9 table. Developer S3–S6 (process level): exits 3, 3, 3 and 2. K6: exit 0 twice.

## Windows PowerShell 5.1 compatibility
Observed PS 5.1.26100.9818 Desktop, CLR 4.0.30319.42000. K1: all 12 files have 0 parse errors and 0 non-ASCII bytes. K3–K6 ran the module under 5.1 without error. A loopback check confirmed that PS 5.1 `Invoke-WebRequest` accepts the `Accept`, `Authorization` and `X-GitHub-Api-Version` headers through `-Headers` (connection refused gives `network_error`, not a header exception). Constructs used: `::new`, `[NullString]::Value`, `switch -CaseSensitive`, generic collections. All are available in 5.1.

Observation for Stage 7, not a finding and not reproduced: `Invoke-WebRequest` in PS 5.1 can emit progress records during real downloads. They don't go to stdout (AC-D1 is unaffected), but setting `$ProgressPreference = 'SilentlyContinue'` in `Http.ps1` is common hardening. Stage 7 could confirm this with a loopback listener.

## U1–U9 vendor assumptions
The doc results were supplied by the orchestrator: a separate read-only agent fetched public vendor documentation, with no authenticated calls. I didn't re-fetch them. Statuses are as given and have not been upgraded.

| # | Doc status (source) | Code match / impact |
|---|---|---|
| U1 | VERIFIED: `description` (nullable), `default_branch`, README 404, `X-GitHub-Api-Version: 2022-11-28` (support ends March 2028). Sources: https://docs.github.com/en/rest/repos/repos?apiVersion=2022-11-28#get-a-repository, https://docs.github.com/en/rest/about-the-rest-api/api-versions. CONTRADICTED/ambiguous: the README endpoint's default media type is raw, and base64 is not stated: https://docs.github.com/en/rest/repos/contents?apiVersion=2022-11-28#get-a-repository-readme. VERIFIED size limits: over 1 MB gives `encoding: "none"`. | The code sends `Accept: application/vnd.github+json` explicitly (`GitHubClient.ps1:15`), so it doesn't rely on the raw default. It checks `encoding -cne 'base64'` and that `content` is a string before decoding (`:32-36`), giving `invalid_response` otherwise. Null description is handled (`:50`). `encoding: "none"` (README over 1 MB) makes the whole GitHub source fail with `invalid_response`: no crash, and it matches the approved §Source requests, but it is undocumented (CR-4). Empty base64 `content` decodes to empty, which renders as README `Not Available`. That base64 is returned under the JSON media type remains **UNVERIFIED**; Stage 7 fixtures assume it. |
| U2 | GitHub partly CONTRADICTED: primary limit is 403 **or** 429 with `x-ratelimit-remaining: 0`; the secondary limit's 403/429 may lack `retry-after`: https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api. Atlassian VERIFIED (429 + Retry-After; some 503s also carry it): https://developer.atlassian.com/cloud/jira/platform/rate-limiting/, https://developer.atlassian.com/cloud/confluence/rate-limiting/ | `Http.ps1:13-22`: 429 is always rate-limited; 403 with remaining `0` or any `Retry-After` is rate-limited. Header lookup is case-insensitive (`WebHeaderCollection`, `-eq`). A secondary-limit 403 without `Retry-After` and with remaining ≠ 0 is reported as `authentication_failed`. This is an **accepted, documented limitation** (architecture Risks). It is not an AC-003 defect, because a sanitized category is still reported and no retry is required. The README note is missing (CR-4). An Atlassian 503 with `Retry-After` maps to `api_error`, which is acceptable. |
| U3 | VERIFIED: fine-grained PAT "Metadata" read for the repo, "Contents" read for `/readme`: https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens | README `:159-160` states this correctly. No code impact. |
| U4 | Description and textarea custom fields are ADF: VERIFIED (search snippet only), https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro. `key`, `fields.summary`, `fields.status.name`: **UNVERIFIED**. Unknown `fields=` IDs being ignored: **UNVERIFIED**. | Code matches the architecture (`JiraClient.ps1:20-46`). A string-valued field is also accepted (`:52-53`, CR-2). If Jira instead rejected an unknown field ID with 400, a misconfigured AC field would fail the whole Jira source with `api_error`, sanitized and with no crash. These remain UNVERIFIED. |
| U5 | VERIFIED via OpenAPI (https://dac-static.atlassian.com/cloud/confluence/openapi-v2.v3.json): `body-format=atlas_doc_format`, `title` string, `body.atlas_doc_format.value`. That `value` is a JSON-encoded string: **UNVERIFIED**. | Defensive: a non-string `value` gives `invalid_response` (`ConfluenceClient.ps1:35-36`); invalid JSON gives `invalid_response` (`:39-40`); a non-object result gives `invalid_response` (`:41-43`). All are source failures, not crashes. If live `value` turned out to be an object, Confluence would always fail with `invalid_response`, so it needs a live check. |
| U6 | VERIFIED: `read:jira-work` is a **classic** scope and `read:page:confluence` a **granular** scope (https://developer.atlassian.com/cloud/jira/platform/scopes-for-oauth-2-3LO-and-forge-apps/, https://developer.atlassian.com/cloud/confluence/scopes-for-oauth-2-3LO-and-forge-apps/). Scoped tokens use the gateway `https://api.atlassian.com/ex/jira/{cloudId}` and `/ex/confluence/{cloudId}` (https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/). Basic `email:api_token` (https://developer.atlassian.com/cloud/jira/platform/basic-auth-for-rest-apis/). Tokens expire after 1 year by default. | The code's Basic header matches (`JiraClient.ps1:16`, `ConfluenceClient.ps1:16`). The base URL is an opaque prefix, and https URLs with a path are accepted (`Config.ps1:26-37`), so the gateway form works. The README omits the classic/granular distinction and the expiry (CR-3). |
| U7 | VERIFIED: all listed nodes and marks exist (https://developer.atlassian.com/cloud/jira/platform/apis/document/structure/). Unhandled in the spec: nodes `blockTaskItem`, `syncBlock`, `bodiedSyncBlock`, `multiBodiedExtension`, `extensionFrame`; marks `underline`, `subsup`, `textColor`, `border`. | The code matches the C6 table (`MarkdownConverter.ps1:6-11, 176-255`). `nestedExpand` is a container (`:10`) and `mediaInline` is in the omitted list (`:8`). Unknown block nodes are dropped with `Omitted=$true` (`:250-253`) and unknown inline nodes the same way (`:91-94`), so the note is added (DC-10, approved). Unknown marks are ignored and their text kept (`:52-62`). No crash. The exact ADF shape of KAN-4's bold label remains **UNVERIFIED** (K6 used the assumed shape). |
| U8 | VERIFIED: Atlassian requires TLS ≥ 1.2 (https://support.atlassian.com/security-and-access-policies/docs/supported-security-protocols-for-atlassian-cloud-products/); GitHub removed TLS 1.0/1.1 (GitHub blog); PS 5.1 needs Tls12 OR-ed in (https://learn.microsoft.com/en-us/security/engineering/solving-tls1-problem) | `Http.ps1:52` uses `-bor`, not an overwrite. Confirmed on loopback. Live negotiation was not exercised. |
| U9 | Atomicity is **not documented** (UNVERIFIED): https://learn.microsoft.com/en-us/dotnet/api/system.io.file.replace, https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-replacefilew. Error 1176 without a backup means the replaced file no longer exists; 1177 means the original survives under the backup name. All files must be on the same volume. | No backup is passed (`[NullString]::Value`, DR-1, `SyncEngine.ps1:95`). In the 1176 case `Replace` throws and the target no longer exists, so the catch **keeps the temp file and names it on stderr** (`:103-104`). Outcome is `output_write_failed` (exit 2). The temp file sits in the same directory, so it is on the same volume. README `:206-212` states this accurately ("the original may be gone while the temporary file … survives; the stderr diagnostic names it"). No finding. **Recommendation, not a finding:** passing a backup path would keep the original recoverable in the 1176/1177 cases. That changes approved design decision DR-1/C8 and would need human approval. |

## Commands executed (all offline; no real credentials; no installs; process-scoped Bypass)
| # | Command | Exit | Time (UTC) |
|---|---|---|---|
| 1 | `git status --short`, `git diff --stat`, `git diff .gitattributes`, `git diff -U0 README.md` | 0 | not captured (ran before #2) |
| 2 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\docsync-cr\cr-checks.ps1 -Repo <repo>`, checks K1–K6 (Invoke-WebRequest/Invoke-DocSyncHttp shadowed in module scope; sentinel env vars set only in the child process; work dir under `%TEMP%`) | 0 | 2026-11-29T23:30:07Z |
| 3 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\docsync-cr\cr-headers.ps1 -Repo <repo>`: `Invoke-DocSyncHttp` against `https://127.0.0.1:1/` (loopback, closed port) with dummy header values | 0 | 2026-11-29T23:30:32Z |
| 4 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -Command '$PSVersionTable…'`; `git hash-object` on the artifacts; change-set fingerprint; `rm -rf C:\Temp\docsync-cr` | 0 | not captured (ran after #3) |

Before run 2, the parent environment had 0 `DOCSYNC_*` variables. The child process removed them again in `finally`.

Cleanup: the `%TEMP%` work directory was removed (`cleanup: work dir removed=True`), the scratch scripts directory was deleted, and `git status` is unchanged apart from this file.

Key raw output:
```
catch#1 types=System.Net.WebException line=60
catch#2 types=System.InvalidOperationException line=76
Invoke-WebRequest call sites in src: 1
timeout WebException -> Category=timeout StatusNull=True Detail=
dns WebException -> Category=network_error
bare IOE -> Category=api_error StatusNull=True Detail=redirect_not_followed
invalid UTF-8 -> IsValid=False (no throw)
bad base64 -> Success=False Category=invalid_response
Protect-DocSyncMarker changed U+FEFF input: False
GitHub description vector: count of exact '<!-- docsync:section jira:begin -->' lines=2; own output parses valid=False
Confluence ADF vector: count of exact '<!-- docsync:section github:end -->' lines=2; own output parses valid=False
Control (mixed case, no U+FEFF): own output parses valid=True
run1 exit=0 stdout={"outcome":"success","exitCode":0,...,"outputUpdated":true}
run2 exit=0 stdout={"outcome":"success","exitCode":0,...,"outputUpdated":false}
run1/run2 bytes identical=True; CR bytes=0; BOM=False; endsWithSingleLF=True
AC label section rendered=True; omission note present=True
sentinel leak=False
files in work dir: docsync.config.json,out.md
github headers: Ok=False Category=network_error StatusNull=True
atlassian headers: Ok=False Category=network_error StatusNull=True
TLS after call: Tls12
```
I also cite the developer's Stage 5 sanity checks S1–S11 (implementation-summary.md) as the developer's own evidence. Where I re-checked them (S1 parse/ASCII, S8 DR-11), my results agree.

---

## Cycle 2 — 2026-11-30
A targeted re-review of CR-1 and CR-2 only, after developer fix cycle 1. It is not a full re-review. No application code was modified.

**Verdict: PASS.** 0 BLOCKING, 0 MAJOR. CR-1 and CR-2 are CLOSED. CR-3, CR-4 and CR-5 stay open as MINOR documentation corrections for Stage 8. One new MINOR item, CR-6, records a documented limitation.

### Inputs and change verification
- `implementation-summary.md`: `git hash-object` = `47fe1d71aa7d48b652519e5170a09d4f10388753`. This matches the stated re-approval, and the file has a "Fix cycle 1 (CR-1, CR-2)" section.
- Code change-set fingerprint, recomputed with the approvals.md method: `cb1b3c8f6f93ff53a4bbda4483835b51efa474e7`. This matches the re-approved fingerprint (cycle 1 was `68f1ec3…`).
- Only two application files changed. Compared with my cycle-1 listing, these two have new sizes and a new modification time of 05:09:

  | File | Cycle-1 size | Cycle-2 size |
  |---|---|---|
  | `src/DocSync/MarkdownConverter.ps1` | 19155 | 19335 |
  | `src/DocSync/DocumentBuilder.ps1` | 10382 | 10541 |

  All the other application files have the same sizes as in cycle 1 and pre-review modification times (04:43–04:50): the other 10 `src` files, `docsync.config.example.json` (338), `README.md` (12375) and `.gitattributes` (216). `git diff --stat` still shows README +118 and `.gitattributes` +2. The developer's claim holds.

### Closure of CR-1 and CR-2
| ID | Fix location | Requirement / design check | Evidence (this cycle) | Status |
|---|---|---|---|---|
| CR-1 (MAJOR) | `src/DocSync/MarkdownConverter.ps1:447`, comment at `:442-443` | This is the fix the review specified: U+FEFF is removed before `-replace '(?i)(<!--\s*docsync):', '$1\:'`. It keeps DR-6 (case-insensitive and whitespace-tolerant), the architecture's "Content as data" rule, and FR-006/AC-005/AC-006. The function stays pure, with no new dependency. All source-derived text reaches this function (`DocumentBuilder.ps1:27`, `:34`). | K5 re-run: `Protect-DocSyncMarker` output `<!-- docsync\:section jira:begin -->`, with no U+FEFF left. GitHub-description vector: 1 real `jira:begin` line, and DocSync's own output parses valid=True (cycle 1: 2 lines, False). Confluence ADF vector: 1 real `github:end` line, parses valid=True (cycle 1: 2 lines, False). | **CLOSED** |
| CR-2 (MINOR) | `src/DocSync/DocumentBuilder.ps1:56`, comment at `:55` | Uses the same chain as the README (`:82-83`): normalize, demote headings by 3, then protect and normalize. Matches the architecture rule "every heading … demoted by 3 levels, capped at 6". The Q-015 order and the `Not Available` fallback (`:57`) are unchanged. No new helper. | The string field `"# H1\n\ntext\n\n## H2"` gives `#### H1`, `text`, `##### H2`. The Jira body has 0 H1/H2 lines apart from `## Jira Issue`. End to end (below), the string field `# AC heading` renders as `#### AC heading`. | **CLOSED** |

### Directly related regression checks
| Check | Result |
|---|---|
| Neutralizing a plain mixed-case look-alike still works (`<!--  DOCSYNC:section jira:begin -->`, with an extra space and no U+FEFF) | The neutralized line `<!--  DOCSYNC\:section …` is present, and the output parses valid=True |
| Two end-to-end runs with HTTP mocked, sentinel env vars, a configured string AC field, and U+FEFF look-alike text inside the Jira description | run1 exit 0, `outputUpdated:true`; run2 exit 0, `outputUpdated:false`; both runs byte-identical; output parses valid; 0 U+FEFF in the file; 0 CR bytes; stderr empty; no sentinel leak; the work directory holds only `docsync.config.json` and `out.md` |

No regression was found.

Side effect, assessed as acceptable: U+FEFF is now removed from source text inside fenced code blocks too, where normalization would otherwise keep it. U+FEFF carries no meaning there, the result is still deterministic, and Q-019 fidelity is unaffected.

I did not re-check the fence-awareness of `Step-MarkdownHeading` in this cycle. That code is unchanged, and Stage 7 Q6 covers it.

### New findings
| ID | Severity | Location | Evidence | Recommendation | Affects |
|---|---|---|---|---|---|
| CR-6 | MINOR (documented limitation) | `src/DocSync/DocumentBuilder.ps1:184-240` (`ConvertFrom-DocSyncDocument`, rule-4 check at `:220`); whole-document normalization at `:181` | This is the developer's stated residual risk (implementation-summary.md, "Fix cycle 1"). The parser doesn't remove U+FEFF before its line checks. So a **hand-edited** section of an existing valid document containing `<!-- <U+FEFF>docsync:…` passes validation. If that source then fails, the section is carried forward and normalization deletes the U+FEFF, which writes a real marker. The next run then refuses the file (exit 3). | **Acceptable as a documented limitation; no code change required now.** It can't come from source content any more (CR-1 is closed). It needs a person to plant an invisible character inside a marker look-alike in the output file, which the README already says DocSync owns and which shouldn't be edited manually. It fails closed: no data loss, no overwrite of a non-DocSync file, no credential exposure. Stage 8: add one sentence to the README "The output file" section, or optionally apply the parser hardening from cycle 1 (remove U+FEFF in `ConvertFrom-DocSyncDocument` before the rule 2–4 checks) in a future change, with approval. | FR-006 (hand-edited input only); DR-6 |

### Status of the cycle-1 findings
| ID | Severity | Status |
|---|---|---|
| CR-1 | MAJOR | CLOSED (cycle 2) |
| CR-2 | MINOR | CLOSED (cycle 2) |
| CR-3 | MINOR | OPEN: documentation correction deferred to Stage 8 (README scope types, token expiry) |
| CR-4 | MINOR | OPEN: documentation correction deferred to Stage 8 (README over 1 MB; secondary-limit 403) |
| CR-5 | MINOR | OPEN: documentation correction deferred to Stage 8 (stale README Status section) |
| CR-6 | MINOR | OPEN: documented limitation; a README sentence for Stage 8, with optional future hardening |

### U1–U9
Unchanged from cycle 1. The fix touched no client, HTTP or file-writing code. These items remain UNVERIFIED for later verification:
- U1: base64 content under the JSON media type
- U4: the Jira response shape, and whether unknown `fields=` IDs are ignored
- U5: that `value` is a JSON-encoded string
- U7: the ADF shape of KAN-4's bold label
- U9: `File.Replace` atomicity

The U2 secondary-limit nuance stays an accepted limitation (CR-4).

### Commands executed (cycle 2; offline, no real credentials, no installs, process-scoped Bypass)
| # | Command | Exit | Time (UTC) |
|---|---|---|---|
| 1 | `git hash-object` on the summary and every file in the change set; fingerprint via `git hash-object --stdin`; `git diff --stat`; `git status --short` | 0 | not captured (before #3) |
| 2 | `stat -c '%s %y %n'` on every application file | 0 | not captured (before #3) |
| 3 | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\docsync-cr2\cr2-checks.ps1 -Repo <repo>`: K5 re-run, CR-2 check, and the regression checks. `Invoke-WebRequest` was shadowed to throw and `Invoke-DocSyncHttp` was mocked in module scope; sentinel env vars existed only in the child process; work directory `%TEMP%\docsync-cr2-<guid>` | 0 | 2026-11-29T23:46:49Z – 23:46:51Z |
| 4 | `rm -rf C:\Temp\docsync-cr2` (my own scratch script only); recount of `%TEMP%\docsync-test-*` | 0 | not captured (after #3) |

Before the run, the parent environment had 0 `DOCSYNC_*` variables. Cleanup:
- My own `%TEMP%\docsync-cr2-<guid>` folder was removed (`cleanup: own work dir removed=True`).
- My scratch-script folder was removed.
- The pre-existing `%TEMP%\docsync-test-*` folders were **not touched**: 475 before and 475 after.

Key raw output:
```
Protect output: '<!-- docsync\:section jira:begin -->' containsFEFF=False
GitHub description vector: exact jira:begin lines=1; own output parses valid=True
Confluence ADF vector: exact github:end lines=1; own output parses valid=True
Control (mixed case + extra space, no U+FEFF): neutralized line present=True; own output parses valid=True
Select output lines: #### H1 |  | text |  | ##### H2 | ...
H1/H2 lines in Jira body (excluding '## Jira Issue'): 0
run1 exit=0 stdout={"outcome":"success","exitCode":0,...,"outputUpdated":true}
run2 exit=0 stdout={"outcome":"success","exitCode":0,...,"outputUpdated":false}
stderr run1=[] run2=[]
bytes identical=True; output parses valid=True; U+FEFF bytes in file=False; CR bytes=0
AC heading demoted to '#### AC heading'=True; sentinel leak=False; files=docsync.config.json,out.md
```

### Final verdict
**PASS.** There are no BLOCKING and no MAJOR findings. CR-1 and CR-2 are closed against the approved requirements, architecture (DR-6, C6/C7) and implementation plan (T8/T9), with no related regression. The remaining items are MINOR and deferred to Stage 8: CR-3, CR-4, CR-5 and CR-6.
