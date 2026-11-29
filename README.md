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
a subagent, and stops at every approval gate.

## Agent Responsibilities

| Agent | Responsibilities |
|-------|------------------|
| `requirements-agent` | Retrieves stories from Jira, Confluence, or local docs (read-only); writes FR/NFR, acceptance criteria, and clarification questions → `requirements.md` |
| `architecture-agent` | Designs components, technology, and data flow → `architecture.md`; addresses review findings; writes a dependency-ordered `impl-plan.md` |
| `developer-agent` | Implements approved tasks only, with minimal code and proper error handling; fixes review and verification findings; never commits or pushes |
| `quality-agent` | Independent design review, code review, and test execution → `design-review.md`, `code-review.md`, `verification-report.md` (PASS/FAIL with real evidence) |

## SDLC Stages

| # | Stage | Owner | Artifact (`docs/sdlc/<work-item-id>/`) |
|---|-------|-------|----------------------------------------|
| 1 | Requirements gathering & clarification | requirements-agent | `requirements.md` |
| 2 | Architecture | architecture-agent | `architecture.md` |
| 3 | Design review | quality-agent | `design-review.md` (must PASS) |
| 4 | Implementation planning | architecture-agent | `impl-plan.md` |
| 5 | Implementation | developer-agent | code + `implementation-summary.md` |
| 6 | Code review | quality-agent | `code-review.md` |
| 7 | Verification | quality-agent | tests + `verification-report.md` |
| 8 | Pull request creation & merge | orchestrator | `pr-description.md`, `CHANGELOG.md`, GitHub PR |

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
- **GitHub** (`mcp__github__*`): used only by the orchestrator in stage 8 to create, inspect, and
  merge PRs after approval. The token comes from the `GITHUB_PAT` environment variable.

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

Framework scaffolding is in place (instructions, subagents, skill, design). The Automated
Documentation Sync application hasn't been implemented yet.
