# CapstoneClaude

An end-to-end **Agentic SDLC** pipeline built with the Claude Code CLI, demonstrated on the
**Automated Documentation Sync** use case — keeping project documentation consistent with the
code it describes.

The pipeline uses Claude Code subagents, instructions, skills, hooks and MCP integrations where
they add value. It is designed to be reusable and independent of any specific user story.

## SDLC Stages

| # | Stage | Purpose |
|---|-------|---------|
| 1 | Requirements gathering & clarification | Capture the user story, resolve ambiguities, define acceptance criteria |
| 2 | Architecture design | Propose components, data flow and integration points |
| 3 | Design review | Critically review the design for gaps, risks and trade-offs |
| 4 | Implementation planning | Break the approved design into ordered, testable tasks |
| 5 | Implementation (human approval) | Implement tasks, with a human approval gate before changes land |
| 6 | Code review | Review changes for correctness, security and maintainability |
| 7 | Verification | Unit tests, integration tests and output document quality checks |
| 8 | Pull request creation & review | Open a PR with a traceable summary and review it before merge |

## Status

Repository initialized. Pipeline components (agents, skills, hooks, MCP configuration) and
application code are not yet added.
