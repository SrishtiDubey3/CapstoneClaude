## Summary

Implements **KAN-4 — DocSync**, a single-run Windows PowerShell 5.1 command-line tool. It reads
GitHub repository metadata and the README, a Jira issue and a Confluence page, all read-only
with credentials from environment variables, and writes one consolidated Markdown document.

- **Deterministic and idempotent.** Identical input produces byte-identical output, and the
  file is rewritten only when it changes.
- **Partial failures.** A failed source keeps its previous section, or shows
  `Source unavailable`. If every source fails, nothing is written.
- **Protects other files.** It refuses to overwrite a file that isn't a DocSync document.
- **Machine-readable result.** Each run prints one sanitized JSON summary on stdout, with exit
  codes 0 (success), 1 (partial), 2 (all failed or write error) and 3 (invalid config or refused
  output).

The work went through all eight stages of the repository's agentic SDLC framework, with a human
approval at every gate. The full record, including invalidated approvals and failed review
cycles, is in `docs/sdlc/KAN-4/approvals.md`.

## Changes Made

| Area | Files |
|------|-------|
| Application | `src/Sync-Documentation.ps1` (entry script), `src/DocSync/DocSync.psm1` and 10 component files: Config, Http, GitHubClient, JiraClient, ConfluenceClient, MarkdownConverter, DocumentBuilder, SyncEngine, Output, Cli |
| Configuration | `docsync.config.example.json` (no credentials) |
| Tests | `tests/Run-Tests.ps1` (pins Pester 5.7.1), `tests/TestHelpers.ps1`, 9 unit and 2 integration test files, and fixtures under `tests/fixtures/` (8 mocked API responses plus 1 hand-written expected document) |
| Repository | `.gitattributes`: added `tests/fixtures/** -text` so the byte-exact fixtures keep LF line endings on checkout |
| Documentation | `README.md`: DocSync usage, configuration, credentials and scopes, exit codes, output-file behaviour, limitations, tests, and the updated Status section. `CHANGELOG.md` is new. |
| SDLC artifacts | `docs/sdlc/KAN-4/`: requirements, architecture (rev 2), design review (2 cycles), implementation plan, implementation summary (with fix cycle 1), code review (2 cycles), verification report, approvals log and this description |

Review-driven corrections included in this change:
- **Design review (DR-1–DR-11):**
  - DR-1: safe `File.Replace` call
  - DR-2: `rate_limited` category
  - DR-3: execution policy bypassed only for the one `powershell.exe` process
  - DR-6: marker neutralisation
  - DR-7: target re-checked before replacing
  - DR-11: `WebException` caught before `InvalidOperationException`
- **Code review:**
  - CR-1: invisible-character marker forgery
  - CR-2: heading demotion for plain-text acceptance criteria

## Test Evidence

From `docs/sdlc/KAN-4/verification-report.md` (Stage 7, approved):

- **Command:** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`
- **Environment:** Windows PowerShell 5.1.26100, with Pester 5.7.1 pinned.
- **Final run:** **237 passed, 0 failed, 0 skipped, 0 not run**, exit code 0.
- **Earlier runs (recorded, not hidden):**
  - Run 0 exited 127 because a quoting error in the test-runner command meant Pester never ran.
  - Run 1 had 236 passed and 1 failed. The failure was a test defect: a mis-escaped expected
    string. The application's output was correct.
  - No application code was changed during verification.
- **Coverage:** all 26 acceptance criteria pass: AC-001 to AC-015 from Jira and AC-D1 to AC-D11
  derived during clarification. FR-001 to FR-008 and NFR-001 to NFR-004 are traced to tests.
- **Regression tests pass** for DR-11, CR-1 and CR-2, and also DR-1, DR-2, DR-5, DR-6, DR-7, DR-9
  and DR-10, including a real, unmocked file replace.
- **Reviews:**
  - Design review: cycle 1 FAIL (1 blocking), then cycle 2 PASS.
  - Code review: cycle 1 PASS (1 major, 4 minor), then cycle 2 PASS with CR-1 and CR-2 closed.
- **Security checks:**
  - Credentials come only from environment variables and never appear in stdout, stderr or the
    output file.
  - Every HTTP call is a GET, and redirects are not followed.
  - The repository's secret-scan patterns find no matches in the source, tests, fixtures or
    documentation.

**All tests use mocked HTTP responses. This change does not demonstrate compatibility with the
live GitHub, Jira or Confluence APIs.**

## Known Limitations

- **Unverified vendor assumptions.** These rest on documentation or assumptions and are tested
  only against mocks:
  - U1: GitHub returns base64 README content for the JSON media type.
  - U4: the Jira v3 response shape, and whether unknown field IDs are ignored.
  - U5: the Confluence v2 `atlas_doc_format` body value is a JSON string.
  - U7: the exact ADF shape of KAN-4's bold "Acceptance criteria" label.
  - U9: `File.Replace` atomicity.

  Before relying on DocSync, run a supervised live check with read-only credentials.
- **GitHub edge cases.** A README over 1 MB fails the whole GitHub source as
  `invalid_response`. A secondary rate-limit 403 without `Retry-After` is reported as
  `authentication_failed`.
- **Atlassian tokens.**
  - `read:jira-work` is a classic scope and `read:page:confluence` is a granular one.
  - Whether one scoped token can hold both is unverified.
  - Tokens expire, by default after one year.
- **The output file is owned by DocSync.**
  - Text outside its markers is discarded, and edits inside a section are replaced.
  - A hand-edited marker look-alike containing U+FEFF in a carried-forward section can make the
    next run refuse the file (CR-6, fails safe).
  - No concurrency protection.
  - A short race window remains before the replace.
- **Secret-scan hook coverage.** The hook only covers commits that Claude Code makes through its
  Bash or PowerShell tools. It doesn't cover human terminal or IDE commits, or GitHub MCP file
  writes.
- **Out of scope** (per KAN-4): web UI, database, scheduled sync, production deployment, and
  writing back to source systems.

## Reviewer Checklist

- [ ] Requirements and acceptance criteria are met (`requirements.md`; traceability in
      `verification-report.md`)
- [ ] Design is followed (`architecture.md` rev 2; `design-review.md` cycle 2 PASS)
- [ ] Tests pass locally (`powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1` → 237 passed)
- [ ] No secrets in the diff (environment variables only; example config is credential-free)
- [ ] Documentation is updated (README usage, limitations, Status; CHANGELOG)
- [ ] The unverified vendor assumptions are acceptable for merge, or a live check is scheduled

Traceability: KAN-4, `docs/sdlc/KAN-4/`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
