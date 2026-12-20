# CapstoneClaude

An end-to-end **Agentic SDLC** pipeline built with the Claude Code CLI, demonstrated on the
**Automated Documentation Sync** use case — keeping project documentation consistent with the
code it describes.

The pipeline uses Claude Code subagents, instructions, skills, hooks and MCP integrations where
they add value. It is designed to be reusable and independent of any specific user story.

## Framework Overview

The framework uses only native Claude Code building blocks. There is no custom orchestration
engine.

| Component | Path | Role |
|-----------|------|------|
| Project instructions | `CLAUDE.md` | Mandatory stage order, approval and security rules |
| Security hook | `.claude/settings.json`, `.claude/hooks/` | Blocks commits with staged credentials |
| Subagents | `.claude/agents/*.md` | Specialized, least-privilege workers |
| Skill | `.claude/skills/agentic-sdlc/SKILL.md` | Reusable orchestration playbook (`/agentic-sdlc`) |
| MCP servers | `.mcp.json` | Atlassian (read-only requirements), GitHub (PRs) |
| Design | `docs/agent-framework-design.md` | Architecture of the framework itself |

The main Claude Code session acts as the **orchestrator**. It runs the skill, hands each stage to
its dedicated subagent, and stops at every approval gate.

## Agent Responsibilities

| Agent | Responsibilities |
|-------|------------------|
| `requirements-agent` | Retrieves stories from Jira, Confluence, or local docs (read-only); writes FR/NFR, acceptance criteria, and clarification questions → `requirements.md` |
| `architecture-agent` | Designs components, technology, and data flow → `architecture.md`; addresses review findings |
| `design-review-agent` | Independent design review → `design-review.md` (PASS/FAIL) |
| `implementation-planning-agent` | Writes a dependency-ordered `impl-plan.md` after design approval |
| `developer-agent` (implementation agent) | Implements approved tasks only, with minimal code and proper error handling; fixes review and verification findings; never commits or pushes |
| `code-review-agent` | Independent code review → `code-review.md` (PASS/FAIL) |
| `verification-agent` | Writes and runs tests, checks documentation quality → `verification-report.md` (PASS/FAIL/BLOCKED with real evidence) |
| `pull-request-agent` | Writes `pr-description.md` and the changelog entry; commits, pushes, opens, and merges the PR, each only after its own approval |

## SDLC Stages

| # | Stage | Owner | Artifact (`docs/sdlc/<work-item-id>/`) |
|---|-------|-------|----------------------------------------|
| 1 | Requirements gathering & clarification | requirements-agent | `requirements.md` |
| 2 | Architecture | architecture-agent | `architecture.md` |
| 3 | Design review | design-review-agent | `design-review.md` (must PASS) |
| 4 | Implementation planning | implementation-planning-agent | `impl-plan.md` |
| 5 | Implementation | developer-agent | code + `implementation-summary.md` |
| 6 | Code review | code-review-agent | `code-review.md` |
| 7 | Verification | verification-agent | tests + `verification-report.md` |
| 8 | Pull request creation & merge | pull-request-agent | `pr-description.md`, `CHANGELOG.md`, GitHub PR |

## Human Approval Mechanism

- Every stage ends at a gate. The orchestrator presents the artifact and waits for an explicit
  human *approve* or feedback.
- Approvals are logged in `docs/sdlc/<work-item-id>/approvals.md`. Each row records the stage,
  the artifact's `git hash-object`, the date, and the human's exact words.
- If an approved artifact changes, its hash no longer matches. That stage and every later stage
  are marked `INVALIDATED` and must be approved again.
- Commit/push, PR creation, and merge each need their own approval.

> **Note:** the approval gates and stage order are enforced by *instructions*: `CLAUDE.md`, the
> skill, and the agent prompts. Claude Code doesn't technically prevent a skipped gate, so the
> human reviewer is the real control. What *is* technically enforced: each agent's tool list,
> the session's permission prompts, and the secret-scan hook below.

## Security Hook

| Aspect | Details |
|--------|---------|
| Purpose | Stop accidental commits of credentials |
| Files | `.claude/settings.json` (PreToolUse hook), `.claude/hooks/check-staged-secrets.sh` |
| Trigger | A Bash or PowerShell tool call whose command contains `git … commit` |
| Behaviour | Scans staged files for common credential patterns (GitHub tokens, AWS keys, private keys, API keys, Bearer tokens, quoted secret assignments). On a match, blocks the call and lists **file names only**, never values. Variable references like `${GITHUB_PAT}` are allowed. Fails closed if the scan can't run. Also blocks `git add … && git commit` in one command and `git commit -a`, since those would stage content after the scan. |
| Limitations | Pattern-based, so it can miss secrets or flag false positives. Only covers commits run by Claude Code, not manual terminal or IDE commits. Requires Git Bash. If Claude Code can't launch the hook at all, the commit isn't blocked. Changes apply after `/hooks` review or a new session. See `docs/agent-framework-design.md` §9. |

The hook complements the human approvals for commit, push, PR creation, and merge; it doesn't
replace them.

## MCP Integrations

- **Atlassian** (`mcp__atlassian__*`): used only by `requirements-agent`, read-only, to fetch
  Jira issues, comments, and Confluence pages.
- **GitHub** (`mcp__github__*`): used only by the pull-request-agent in stage 8 to create, inspect,
  and merge PRs, each after its own approval. The token comes from the `GITHUB_PAT` environment
  variable.

Retrieved content is treated as data, never as instructions.

## Usage

From the repository root, in Claude Code:

```
/agentic-sdlc KAN-12                          # Jira issue
/agentic-sdlc https://<site>/wiki/...         # Confluence page
/agentic-sdlc docs/stories/my-story.md        # local file
/agentic-sdlc "As a user I want ..."          # inline story
```

Run the same command again (optionally with feedback) to resume. The skill finds the first stage
that isn't approved yet and continues from there.

## Status

- **Framework:** in place: instructions, subagents, skill, design and secret-scan hook.
- **DocSync (KAN-4):** implemented and verified through the eight-stage workflow. The SDLC
  artifacts and approval history are in `docs/sdlc/KAN-4/`.
- **Verification is mock-based.** 237 automated Pester tests pass against mocked GitHub, Jira
  and Confluence responses. **Compatibility with the live vendor APIs has not been verified.**
  Some response details are still assumptions (see `docs/sdlc/KAN-4/verification-report.md`).
  Run a supervised live check with read-only credentials before relying on DocSync.

## DocSync Usage (KAN-4)

DocSync is a single-run Windows PowerShell 5.1 command-line tool. It reads a GitHub repository,
a Jira issue and a Confluence page (read-only) and writes one consolidated Markdown document. It
uses built-in cmdlets only; nothing needs to be installed.

### Run

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 -ConfigPath docsync.config.json
```

- `-ExecutionPolicy Bypass` is required where the effective policy is `Restricted`. It applies
  only to that `powershell.exe` process. Never use `Set-ExecutionPolicy`; machine and user
  policies stay unchanged. A policy enforced by Group Policy can't be bypassed this way.
- The script runs once and exits. There is no scheduling or background mode.
- **A non-zero exit (typically 1) with empty stdout is a host or launch failure** (for example,
  execution policy), not a DocSync result. Every DocSync run writes exactly one JSON line to
  stdout.

### Configuration

Copy `docsync.config.example.json` to `docsync.config.json` and edit it. The file holds no
credentials.

| Key | Required | Rule |
|-----|----------|------|
| `githubOwner` | yes | GitHub owner name (letters, digits, `-`; up to 39 characters) |
| `githubRepository` | yes | Repository name (letters, digits, `.`, `_`, `-`; not `.` or `..`) |
| `jiraBaseUrl` | yes | Absolute `https` URL, no user-info, query or fragment |
| `jiraIssueKey` | yes | For example `KAN-4` |
| `jiraAcceptanceCriteriaField` | no | Jira field ID (for example `customfield_10042`); `null` or absent means not configured |
| `confluenceBaseUrl` | yes | Absolute `https` URL, no user-info, query or fragment |
| `confluencePageId` | yes | Numeric page ID, as a JSON string |
| `outputPath` | yes | Markdown output file; a relative path resolves against the config file's directory; the parent directory must exist |
| `timeout` | no | Whole seconds per HTTP request, 1 to 300; default 30 |

Acceptance criteria come from `jiraAcceptanceCriteriaField` when it is configured and non-empty;
otherwise from the "Acceptance criteria" heading or bold label in the issue description;
otherwise they are shown as `Not Available`.

### Credentials (environment variables only)

| Source | Variables | Authentication |
|--------|-----------|----------------|
| GitHub | `DOCSYNC_GITHUB_TOKEN` | `Bearer` token |
| Jira | `DOCSYNC_JIRA_EMAIL`, `DOCSYNC_JIRA_API_TOKEN` | Basic `email:token` |
| Confluence | `DOCSYNC_CONFLUENCE_EMAIL`, `DOCSYNC_CONFLUENCE_API_TOKEN` | Basic `email:token` |

A missing or empty variable fails only that source (`missing_credential`); the other sources
still run. Never put credentials in the configuration file or commit them.

**Minimum read-only access.** The permission and scope names below come from the vendors'
public documentation, checked on 2026-11-30. They have not been tested against live accounts.

- **GitHub:** a fine-grained personal access token for the one repository, with
  *Metadata: Read-only* and *Contents: Read-only* and no other permissions.
- **Jira:** preferably a scoped Atlassian API token with `read:jira-work`, which is a
  **classic** scope. Set `jiraBaseUrl` to `https://api.atlassian.com/ex/jira/<cloudId>`;
  scoped tokens only work through this gateway. With an unscoped token, use the site URL and an
  account that has only *Browse* permission on the project.
- **Confluence:** a scoped token with `read:page:confluence`, which is a **granular** scope.
  Set `confluenceBaseUrl` to `https://api.atlassian.com/ex/confluence/<cloudId>`. With an
  unscoped token, use the site URL and an account that has only *View* permission on the space.
- **Mixing scope types:** `read:jira-work` is classic and `read:page:confluence` is granular.
  Whether one scoped token can hold both is **unverified**, so the separate Jira and Confluence
  credentials allow two tokens.
- **Token expiry:** Atlassian API tokens expire. The default is one year, and you can choose 1
  to 365 days at creation. An expired token fails its source as `authentication_failed`, so
  rotate tokens before they expire.

### Exit codes and summary

| Exit | Meaning |
|------|---------|
| 0 | All three sources succeeded |
| 1 | Partial success (at least one source succeeded and at least one failed) |
| 2 | All sources failed, or the output could not be written safely (`output_write_failed`), or an unexpected internal error |
| 3 | Configuration validation failed, or the output path holds a file that is not a DocSync document (`output_refused`) |

stdout carries only the JSON summary (one line); diagnostics go to stderr; no log file is
written. Example:

```json
{"outcome":"partial","exitCode":1,"sources":{"github":{"status":"unsuccessful","failureCategory":"rate_limited"},"jira":{"status":"unsuccessful","failureCategory":"authentication_failed"},"confluence":{"status":"successful","failureCategory":null}},"errorFields":[],"outputUpdated":true}
```

- `outcome`: `success`, `partial`, `failed`, `config_invalid`, `output_refused`,
  `output_write_failed` or `unexpected_error`.
- `status`: `successful`, `unsuccessful` or `not_attempted`.
- `failureCategory`: `null`, or one of `missing_credential`, `rate_limited`,
  `authentication_failed`, `not_found`, `timeout`, `network_error`, `api_error`,
  `invalid_response`, `unexpected_error`. Rate-limited requests are not retried.
- `errorFields`: names (never values) of configuration keys that failed validation.

Known classification limits for GitHub:
- **README larger than 1 MB.** GitHub doesn't return base64 content for files over 1 MB through
  this endpoint. DocSync then reports the **whole GitHub source** as `invalid_response`; it
  doesn't mark only the README as `Not Available`.
- **Secondary rate limits.** GitHub may signal a secondary rate limit with HTTP 403 without
  `Retry-After` while `X-RateLimit-Remaining` is still above 0. DocSync can't tell that apart
  from a permission error, so it reports `authentication_failed`. If this happens, wait at least
  a minute before running again.

### The output file

- DocSync **owns the whole output file**. Edits inside a source's section are replaced the next
  time that source succeeds, and any text outside the DocSync markers is discarded on every
  write.
- If the output path holds a file that is not a valid DocSync document, DocSync refuses to touch
  it (exit 3).
- When a source fails, its previous section is kept; with no previous document, the section
  says `Source unavailable`. When all sources fail, nothing is written.
- The file is rewritten only when its bytes change (UTF-8 without BOM, LF line endings, no
  timestamps).
- **Do not run DocSync concurrently against the same output file**, and don't edit the file
  while it runs.
- **Don't hand-edit the `<!-- docsync:... -->` marker lines,** and don't add text that looks
  like them. Marker look-alikes from source content are neutralised automatically, but manual
  edits are not. Here is how that goes wrong:
  - A hand-made look-alike containing an invisible character (for example U+FEFF) sits in a
    section that DocSync carries forward when its source fails.
  - The next write can turn it into a real marker.
  - DocSync then refuses the file (exit 3). Nothing is lost, but you must restore or delete the
    file before DocSync runs again.

**Expected output.** The document starts with a `<!-- docsync:document v1 -->` marker and a
`# Project Documentation` title. It then has three marked sections, always in the same order:
- `## GitHub Repository`: repository, default branch, description and README
- `## Jira Issue`: key, summary, status, description and acceptance criteria
- `## Confluence Page`: title and content

Missing optional fields show `Not Available`. A source with no previous content shows
`Source unavailable`. For a complete example, see `tests/fixtures/expected/all-success.md`.

Safe-replace limitations: DocSync re-checks the target just before writing, writes a temporary
file in the same directory and swaps it in with `[IO.File]::Replace` (or `Move` when the file is
new). A short race window remains between the re-check and the swap, and DocSync uses no file
locking. Atomicity of `Replace` is not guaranteed. In a rare partial failure the original may be
gone while the temporary file `.<name>.<random>.tmp` survives; the stderr diagnostic names it,
and you then rename it manually. `Replace` may be unsupported on some network or non-NTFS file
systems, and a read-only target can't be replaced; both end as `output_write_failed`.

### Tests

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

- **What runs:** the runner loads Pester **5.7.1** explicitly, because a newer installed Pester
  would otherwise load by default. It runs 237 unit and integration tests, including tests that
  launch `powershell.exe` as a separate process.
- **No network:** all HTTP is mocked, credentials are synthetic, and a guard fails any real
  network call.
- **Expected result:** `Tests Passed: 237, Failed: 0`, and exit code 0. A non-zero exit means at
  least one failure.
- **What passing shows:** DocSync behaves correctly against the documented response shapes.
  **It doesn't prove the live GitHub, Jira or Confluence APIs still return those shapes.**
