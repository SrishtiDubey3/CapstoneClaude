# Requirements — KAN-4: Implement DocSync — Automated Documentation Synchronization System
Source: Jira KAN-4, https://capstone-testing.atlassian.net/browse/KAN-4 (cloudId e2735035-0e2d-45db-9fcf-424a342c370b; issue last updated 2026-11-28T18:41:01+05:30; retrieved 2026-11-30). Jira comments: 0.
Revision: 2 (2026-11-30). This revision adds the human-accepted answers to Q-014 to Q-021.
Status: READY FOR APPROVAL

### Provenance key
Every requirement, decision and criterion in this document carries one of these tags:

| Tag | Category | Where it comes from |
|---|---|---|
| **[JIRA]** | Original Jira requirement or acceptance criterion | KAN-4 description: FR-001 to FR-008, NFR-001 to NFR-004, AC-001 to AC-015. The text is verbatim and the IDs are unchanged. |
| **[PO-JIRA]** | Product-owner decision recorded in Jira | KAN-4 description, dated 2026-11-28. Covers Q-001 to Q-011 and Q-013. |
| **[SDLC-2026-11-30]** | Clarification decision accepted 2026-11-30 | Accepted by the human in SDLC stage 1. **Not recorded in Jira.** Covers Q-014 to Q-021. |
| **[DERIVED]** | Derived acceptance criterion (AC-D1 onward) | Written in this document to cover gaps. Each one traces to a [JIRA] requirement plus a [PO-JIRA] or [SDLC-2026-11-30] decision. **Not recorded in Jira.** |

If a [SDLC-2026-11-30] decision ever conflicts with Jira, Jira wins. No such conflict has been found.

## Summary
DocSync is a manually triggered command-line tool. It reads one GitHub repository, one Jira issue and one Confluence page, each named in a JSON configuration file. It combines what it retrieves into one deterministic Markdown document (the example filename is `project-documentation.md`). It writes a sanitized JSON synchronization summary to standard output and returns an exit code that reflects the outcome.

DocSync has to cope with partial and total source failure:
- It keeps earlier content for sources that fail.
- It never overwrites a valid existing document when every source fails.
- It never overwrites a file that isn't a DocSync document.
- It never puts credentials into output, diagnostics or committed files.

Running it repeatedly on unchanged inputs must produce identical content. The tool must be testable with mocked API responses.

Issue type: Story. Priority: Medium. Jira status: To Do. Assignee: unassigned.

## Functional Requirements

### FR-001 [JIRA] — Configuration input
DocSync accepts configuration that names the GitHub repository, the Jira issue and the Confluence page.

**[PO-JIRA] Q-003:** The configuration is a JSON file. It contains:
- the GitHub repository owner and name
- the Jira base URL and issue key
- the Confluence base URL and page ID
- the Markdown output path
- an optional HTTP timeout setting

All configured source identifiers are mandatory. Credentials are never stored in the configuration file. A credential-free example configuration is delivered during implementation.

**[PO-JIRA] Q-008:** The output path can be configured. The default example filename is `project-documentation.md`.

**[PO-JIRA] Q-010:** A person runs synchronization manually through a command-line entry script.

**[SDLC-2026-11-30] Q-015:** The configuration may include an optional setting, `jiraAcceptanceCriteriaField`, holding a Jira field ID.

**[SDLC-2026-11-30] Q-021:** If the optional HTTP timeout is present, it must be within 1 to 300 seconds inclusive. Any other value fails configuration validation. When the setting is absent, the timeout is 30 seconds.

**[SDLC-2026-11-30] Q-016 and Q-017:** When configuration validation fails:
- No API request is made.
- The output is not modified.
- The JSON summary is still written to stdout, with all three sources marked "not attempted".
- The exit code is 3.

### FR-002 [JIRA] — GitHub retrieval
DocSync retrieves the GitHub repository metadata and README content.

**AC-009 and [PO-JIRA] Q-004:** The metadata includes the repository description and the default branch. The description, default branch and README content are optional fields.

### FR-003 [JIRA] — Jira retrieval
DocSync retrieves the Jira issue key, summary, description, status and, when available, the acceptance criteria.

**[PO-JIRA] Q-004:** The description and the acceptance criteria are optional fields.

**[PO-JIRA] Q-006:** Acceptance criteria come either from the issue description or from a configured dedicated field. DocSync must not assume any universal custom-field ID.

**[SDLC-2026-11-30] Q-015:** DocSync applies these rules in order:
1. If `jiraAcceptanceCriteriaField` is configured and that field is non-empty on the issue, DocSync uses the field's value.
2. Otherwise, DocSync uses the section under an "Acceptance criteria" heading in the issue description.
3. If neither exists, the acceptance criteria are shown as `Not Available`.

### FR-004 [JIRA] — Confluence retrieval
DocSync retrieves the Confluence page title and documentation content.

**[PO-JIRA] Q-004:** The page body content is an optional field.

### FR-005 [JIRA] — Consolidated Markdown output
DocSync normalizes the retrieved information and combines it into a structured Markdown document named `project-documentation.md`.

**[PO-JIRA] Q-008:** The output path comes from configuration. `project-documentation.md` is the default example filename, not a fixed name.

**[PO-JIRA] Q-009:** Operational summary values are not embedded in the generated Markdown.

**[PO-JIRA] Q-011:** The generated Markdown contains no dynamic timestamps, run IDs, execution durations or other run-specific values.

**[SDLC-2026-11-30] Q-019:** Normalization follows these fidelity rules:
- Headings, paragraphs, lists, links and code blocks are kept.
- Tables may be flattened to plain text.
- Confluence macros, images and mentions are dropped, and the generated document includes a note saying so.

### FR-006 [JIRA] — Repeatable synchronization
DocSync supports repeated runs by updating the existing output without duplicating sections.

**[PO-JIRA] Q-002:** When at least one source succeeds:
- Sections for the sources that succeeded are updated.
- Sections for failed sources keep their earlier content, if a valid existing document is available.
- Duplicate sections are never introduced.

**[PO-JIRA] Q-001:** A valid existing document is a previously generated DocSync Markdown document that is readable, is not empty, and contains the expected GitHub, Jira and Confluence sections. The Architecture stage defines a deterministic way to recognize such a document.

**[SDLC-2026-11-30] Q-018:** If the output path holds a file that is not a valid DocSync document, DocSync refuses to overwrite it. It reports an error and leaves the file untouched.

### FR-007 [JIRA] — Graceful failure handling
DocSync handles all of these gracefully:
- unavailable sources
- missing fields
- authentication failures
- resource-not-found responses
- API failures

**[PO-JIRA] Q-004:** A missing optional field is shown as `Not Available`. A missing resource, an unusable response, an authentication failure or any other retrieval failure counts as a **source failure**.

**[PO-JIRA] Q-005:** Each HTTP request uses a configurable timeout, 30 seconds by default. A timeout counts as a source retrieval failure. Complex retries are not required unless the architecture review justifies them.

**[PO-JIRA] Q-013:** When a source fails and no valid earlier content exists for it, its section contains the placeholder `Source unavailable`.

**[PO-JIRA] Q-001 and Q-002:** When all sources fail, DocSync reports failure and leaves the existing output unchanged.

**[SDLC-2026-11-30] Q-016:** If one source's credential environment variable is missing or empty, that source fails. The other sources continue.

### FR-008 [JIRA] — Synchronization summary
DocSync produces a summary showing which source retrievals succeeded and which failed.

**AC-015:** Every synchronization attempt produces a summary that reports GitHub, Jira and Confluence separately as successful, unsuccessful or not attempted. Each failed source includes a sanitized failure category.

**[PO-JIRA] Q-009:** The summary is a separate, sanitized JSON document written to stdout.

**[SDLC-2026-11-30] Q-017:**
- stdout carries only the JSON summary.
- Diagnostics go to stderr.
- No log file is written.
- Exit codes:
  - 0: all sources succeeded
  - 1: partial success
  - 2: all sources failed
  - 3: configuration validation failed

## Non-Functional Requirements

### NFR-001 [JIRA] — Security / credentials
Credentials are supplied securely through environment variables or another approved mechanism. They are never hardcoded, logged or committed.

**[PO-JIRA] Q-007:** Credentials come from environment variables and must be scoped to read-only access. Variable names and authentication details are Architecture decisions. MCP credentials are not assumed to be available.

**[PO-JIRA] Q-003:** Credentials are never stored in the configuration file.

**[SDLC-2026-11-30] Q-017:** With no log file, the "logs" in NFR-001 and AC-008 means stderr diagnostics.

### NFR-002 [JIRA] — Maintainability
External integrations, document generation and synchronization logic are kept in separate, maintainable components.

### NFR-003 [JIRA] — Testability
The tool supports deterministic automated tests that use mocked external API responses.

**[SDLC-2026-11-30] Q-020:** AC-007 is treated as a minimum test list. AC-D5 adds to it.

### NFR-004 [JIRA] — Determinism
Repeated synchronization with the same source data produces the same document content.

**[PO-JIRA] Q-002:** This also applies when the existing state is equivalent.

**[PO-JIRA] Q-011:** No run-specific values appear in the Markdown.

## Acceptance Criteria

### Original Jira acceptance criteria [JIRA]
The text of each criterion is verbatim from Jira. The arrow shows the requirements it traces to. Traces stated in Jira are marked *(Jira)*. Traces I inferred are marked *(derived)*.

- **AC-001** → FR-002, FR-003, FR-004, FR-005 *(derived)*
  When all three sources are available, synchronization generates a Markdown document containing GitHub, Jira, and Confluence sections.
- **AC-002** → FR-005, FR-007 *(derived)*
  When a source contains missing optional fields, synchronization completes and marks those fields as Not Available.
- **AC-003** → FR-007, FR-008 *(derived)*
  When an individual source returns an authentication error, Not Found response, timeout, or API failure, synchronization reports the failure and preserves successfully retrieved information.
- **AC-004** → FR-006, FR-007, FR-008 *(derived)*
  When all sources fail, synchronization reports failure and does not overwrite an existing valid document.
- **AC-005** → FR-006, NFR-004 *(derived)*
  When synchronization is repeated with unchanged input, the generated document contains no duplicate sections and its content remains unchanged.
- **AC-006** → FR-006 *(derived)*
  When source content changes, the corresponding generated documentation is updated.
- **AC-007** → NFR-003 *(derived)*
  Automated tests cover successful synchronization, missing fields, API failures, repeated synchronization, and changed source content. *(This is a minimum list, per Q-020.)*
- **AC-008** → NFR-001 *(derived)*
  No credentials or sensitive authentication information appear in generated documentation, logs, or committed files.
- **AC-009** → FR-002 *(Jira)*
  When GitHub is available, synchronization retrieves the repository metadata (description, default branch) and README content.
- **AC-010** → FR-004 *(Jira)*
  When Confluence is available, synchronization retrieves the page title and documentation content.
- **AC-011** → NFR-002 *(Jira)*
  Source integration, document generation, and synchronization logic are implemented as separate components that can be tested independently.
- **AC-012** → FR-007, FR-008 *(Jira)*; FR-006 *(derived)*
  When at least one source fails and at least one source succeeds, synchronization updates only the sections of the successful sources, preserves previously retrieved content for failed sources when a valid existing document is available, otherwise includes a deterministic unavailable-source placeholder, and reports each failed source with its failure category.
- **AC-013** → FR-001 *(Jira)*
  DocSync accepts a valid credential-free JSON configuration containing all mandatory source identifiers and the Markdown output path. The optional HTTP timeout defaults to 30 seconds. Missing or invalid mandatory configuration values cause a clear validation failure before external API requests or output modifications.
- **AC-014** → FR-003 *(Jira)*
  DocSync retrieves the configured Jira issue key, summary, description, status, and acceptance criteria when available. Missing optional fields are represented as Not Available. Retrieval failures follow the existing source-failure requirements.
- **AC-015** → FR-008 *(Jira)*; NFR-001 *(derived)*
  Every synchronization attempt produces a summary identifying GitHub, Jira, and Confluence individually as successful, unsuccessful, or not attempted, as applicable. Failed sources include a sanitized failure category. No credentials or sensitive authentication information may appear in the summary.

### Derived acceptance criteria [DERIVED] — not recorded in Jira
Each criterion below fills a coverage gap. It is limited to what Jira and the accepted decisions already say.

**AC-D1 — JSON summary on stdout** → FR-008, NFR-001 (sources: Q-009 [PO-JIRA], Q-017 [SDLC-2026-11-30])
Given any synchronization run, when the run ends:
- stdout contains exactly one JSON document, which is the synchronization summary, and nothing else.
- Diagnostic output appears only on stderr.
- No log file is created.
- The generated Markdown contains no summary values, such as success or failure status or failure categories.

**AC-D2 — CLI entry script** → FR-001 (source: Q-010 [PO-JIRA])
Given a configuration file path, when a user runs the command-line entry script, synchronization runs once and then exits. The tool has no scheduling or background mode.

**AC-D3 — No run-specific values** → FR-005, NFR-004 (source: Q-011 [PO-JIRA])
Given identical mocked source data, when synchronization runs twice at different times:
- The two generated documents are byte-identical.
- The Markdown contains no timestamps, run IDs, durations or other run-specific values.

**AC-D4 — Credential-free example configuration** → FR-001, NFR-001 (source: Q-003 [PO-JIRA])
- The delivered example configuration file is valid JSON.
- It contains every mandatory setting.
- It contains no credential, token or password fields or values.
- DocSync reads no credentials from the configuration file.

**AC-D5 — Mocked, deterministic tests** → NFR-003 (sources: AC-007, Q-020 [SDLC-2026-11-30])
The automated test suite:
- runs without network access, using mocked GitHub, Jira and Confluence responses
- produces the same results when run repeatedly

In addition to the AC-007 minimum, it covers:
- configuration validation, including the timeout range
- all sources failing
- partial synchronization
- the summary contents
- exit codes
- refusal to overwrite a non-DocSync file
- the Markdown fidelity rules
- acceptance-criteria field precedence
- a missing credential for one source
- credentials being absent from output, the summary and stderr

**AC-D6 — Configuration validation, including the timeout range** → FR-001, FR-008 (sources: AC-013, Q-016, Q-017, Q-021 [SDLC-2026-11-30])
Given a configuration with any of these problems:
- a mandatory value is missing or invalid
- `timeout` is present but isn't a number between 1 and 300 inclusive

when synchronization runs:
- No external API request is made.
- The output path is not modified.
- stdout carries the JSON summary, with GitHub, Jira and Confluence all marked "not attempted".
- The exit code is 3.

Given a valid configuration with no timeout setting, the timeout used is 30 seconds. Given a timeout of 1 or 300, the configuration is accepted.

**AC-D7 — Exit codes** → FR-008 (source: Q-017 [SDLC-2026-11-30])
Given a valid configuration, when synchronization runs, the exit code is:
- 0 if all three sources succeed
- 1 if at least one source succeeds and at least one fails
- 2 if all three sources fail

Exit code 3 is covered by AC-D6.

**AC-D8 — Refusing to overwrite a non-DocSync file** → FR-006, FR-007 (source: Q-018 [SDLC-2026-11-30])
Given that the configured output path holds a file that is not a valid DocSync document, as defined by Q-001, when synchronization runs:
- The file is left byte-for-byte unchanged.
- An error is reported.

**AC-D9 — Markdown fidelity** → FR-005 (source: Q-019 [SDLC-2026-11-30])
Given source content that contains headings, paragraphs, lists, links, code blocks, tables, Confluence macros, images and mentions, when the document is generated:
- Headings, paragraphs, lists, links and code blocks appear as their Markdown equivalents.
- Table content appears, as a Markdown table or as flattened plain text.
- Confluence macros, images and mentions are left out, and the document includes a note that such content was omitted.

**AC-D10 — Precedence of the acceptance-criteria field** → FR-003 (sources: Q-006 [PO-JIRA], Q-015 [SDLC-2026-11-30])
- **Field wins:** Given that `jiraAcceptanceCriteriaField` is configured and non-empty on the issue, the Jira acceptance criteria come from that field, even if the description also has an "Acceptance criteria" heading.
- **Description fallback:** Given that the field isn't configured, or is empty, and the description has an "Acceptance criteria" heading, the acceptance criteria are the content of that section.
- **Neither present:** Given neither, the acceptance criteria are `Not Available`.

**AC-D11 — Missing credential for one source** → FR-007, FR-008, NFR-001 (source: Q-016 [SDLC-2026-11-30])
Given a valid configuration where one source's credential environment variable is missing or empty, when synchronization runs:
- That source is reported as unsuccessful, with a sanitized failure category.
- The other sources are still attempted.
- The exit code follows AC-D7.

### Traceability matrix

**Requirement → acceptance criteria**

| Requirement | Jira ACs | Derived ACs | Coverage |
|---|---|---|---|
| FR-001 | AC-013 | AC-D2, AC-D4, AC-D6 | Full |
| FR-002 | AC-001, AC-009 | — | Full |
| FR-003 | AC-001, AC-014 | AC-D10 | Full |
| FR-004 | AC-001, AC-010 | — | Full |
| FR-005 | AC-001, AC-002 | AC-D3, AC-D9 | Full |
| FR-006 | AC-004, AC-005, AC-006, AC-012 | AC-D8 | Full |
| FR-007 | AC-002, AC-003, AC-004, AC-012 | AC-D8, AC-D11 | Full |
| FR-008 | AC-003, AC-004, AC-012, AC-015 | AC-D1, AC-D6, AC-D7, AC-D11 | Full |
| NFR-001 | AC-008, AC-015 | AC-D1, AC-D4, AC-D11 | Full for behaviour. The read-only scope of credentials (Q-007) can't be checked by automated tests; see Remaining gaps. |
| NFR-002 | AC-011 | — | Full |
| NFR-003 | AC-007 | AC-D5 | Full |
| NFR-004 | AC-005 | AC-D3 | Full |

**Acceptance criterion → requirements:** Every AC from AC-001 to AC-015 and every AC-D from AC-D1 to AC-D11 maps to at least one FR or NFR, as shown above. No criterion is left without a requirement.

**Remaining gaps (not blocking):**
- **G-1:** Whether credentials have **read-only scope** (Q-007) is a property of the credentials the operator provisions. DocSync's behaviour can't show it. Suggested check: Architecture documents the minimum read-only scopes, and the Review stage confirms them.

## Assumptions & Constraints

**Constraints:**
- **C-1 — Implementation preference (for Architecture to confirm; not decided) [JIRA]:** PowerShell 5.1, REST APIs, JSON, Markdown and Pester, "subject to Architecture Agent review".
- **C-2:** Credentials come only from environment variables, scoped read-only. They never appear in the config file, the Markdown, stderr, the summary or committed files. [JIRA NFR-001; PO-JIRA Q-003, Q-007; SDLC Q-017]
- **C-3:** The standalone application doesn't depend on MCP credentials or tooling. [PO-JIRA Q-007]
- **C-4:** DocSync is read-only towards source systems. [JIRA Out of Scope]
- **C-5:** The HTTP timeout is 1 to 300 seconds, 30 by default. Complex retries are not required unless Architecture justifies them. [PO-JIRA Q-005; SDLC Q-021]
- **C-6:** These are delegated to Architecture:
  - how to recognize a valid existing DocSync document (Q-001)
  - credential variable names and authentication details (Q-007)
  - whether any retry is justified (Q-005)
- **C-7:** Synchronization is triggered manually from a CLI. stdout carries only JSON. Diagnostics go to stderr. There is no log file. Exit codes are 0, 1, 2 and 3. [PO-JIRA Q-010; SDLC Q-017]

**Assumptions:**
- **A-1:** If all sources fail and no output file exists, no output file is created. This follows from "leave the existing output unchanged" (Q-002).
- **A-2:** One run synchronizes exactly one GitHub repository, one Jira issue and one Confluence page.
- **A-3:** The generated Markdown has the GitHub, Jira and Confluence sections in a fixed, deterministic order (NFR-004).
- **A-4:** `Not Available` (missing optional field) and `Source unavailable` (failed source with no earlier content) are distinct literal strings and appear exactly as written.
- **A-5:** A document whose sections contain `Source unavailable` placeholders still counts as a valid DocSync document. The placeholder is carried forward as earlier content if that source fails again.
- **A-6:** The "Phase 4E" approvals referenced in Jira happened outside this repository. This document relies only on Jira content and the decisions accepted on 2026-11-30.
- **A-7:** Every source needs a credential environment variable. Q-016 treats a missing credential as a source failure. Architecture sets the variable names.
- **A-8:** The omission note required by Q-019 is fixed text. It contains no run-specific values (Q-011).

**Dependencies:**
- The GitHub, Jira Cloud and Confluence Cloud REST APIs must be reachable, and suitably scoped read-only credentials must be available for each.
- A test framework that can mock REST calls (Pester, per C-1, pending Architecture).

## Out of Scope
Listed in Jira [JIRA]:
- A web-based user interface
- Database storage
- Scheduled background synchronization (also confirmed by Q-010)
- Production deployment
- An enterprise authentication implementation
- Writing changes back to source systems

Implied by decisions:
- Complex retry mechanisms, unless Architecture justifies them (Q-005)
- Embedding operational or summary values in the Markdown (Q-009)
- A log file (Q-017)
- Recording the Q-014 to Q-021 decisions or the AC-D criteria in Jira (Q-020)

## Resolved Clarifications

### Resolved by product-owner decisions in Jira [PO-JIRA], dated 2026-11-28
| Q | Topic | Resolution (summary; Jira text is authoritative) | Folded into |
|---|---|---|---|
| Q-001 | Existing valid document | A readable, non-empty, previously generated DocSync document with all three sections. Architecture defines how it is recognized. It is never overwritten when all sources fail. | FR-006, FR-007, AC-004 |
| Q-002 | Partial synchronization | Successful sections are updated. Failed sources keep earlier content, or get a placeholder if there is none. Failures are reported. No duplicates. Deterministic. When all sources fail, the output is left unchanged. | FR-006, FR-007, AC-012 |
| Q-003 | Configuration format | JSON with the source identifiers, output path and optional timeout. No credentials. An example configuration is provided. | FR-001, NFR-001, AC-D4 |
| Q-004 | Optional fields | GitHub description, default branch and README. Jira description and acceptance criteria. Confluence body. A missing optional field is `Not Available`; a retrieval failure is a source failure. | FR-002, FR-003, FR-004, FR-007 |
| Q-005 | API timeout | Configurable, 30 seconds by default. A timeout is a source failure. No complex retries. | FR-007, C-5 |
| Q-006 | Jira acceptance-criteria source | Taken from the description or from a configured field. No universal field ID is assumed. | FR-003, AC-D10 |
| Q-007 | Credential mechanism | Environment variables with read-only scope. Names are an Architecture decision. No MCP credentials. | NFR-001, C-2, C-3 |
| Q-008 | Output path | Configurable. The default example is `project-documentation.md`. | FR-001, FR-005 |
| Q-009 | Summary location and format | Sanitized JSON on stdout. Not embedded in the Markdown. | FR-005, FR-008, AC-D1 |
| Q-010 | Trigger | A manual CLI entry script. No scheduling. | FR-001, AC-D2 |
| Q-011 | Run-specific values | None allowed in the Markdown. | FR-005, NFR-004, AC-D3 |
| Q-013 | Placeholder format | `Source unavailable` | FR-007, AC-012 |

### Resolved by clarification decisions [SDLC-2026-11-30] — accepted by human in SDLC stage 1, not recorded in Jira
| Q | Topic | Accepted answer | Folded into |
|---|---|---|---|
| Q-014 | Missing Q-012 | Q-012 is missing from the source story and is not applicable to the current implementation. (No evidence shows it was formally withdrawn, and this document doesn't claim that.) | Notes |
| Q-015 | Acceptance-criteria field vs description | Optional config setting `jiraAcceptanceCriteriaField`. If it is configured and non-empty on the issue, it wins. Otherwise the "Acceptance criteria" section of the description is used. Otherwise `Not Available`. | FR-001, FR-003, AC-D10 |
| Q-016 | Summary when no source is attempted; missing credentials | A configuration-validation failure still writes the JSON summary, with all sources "not attempted". A missing or empty credential variable is a per-source failure, and the other sources continue. | FR-001, FR-007, AC-D6, AC-D11 |
| Q-017 | Exit codes and output channels | 0 = all succeeded, 1 = partial, 2 = all failed, 3 = config validation failed. stdout carries only the JSON summary. Diagnostics go to stderr. No log file. | FR-008, NFR-001, AC-D1, AC-D6, AC-D7 |
| Q-018 | Existing file that isn't a DocSync document | Refuse to overwrite it. Report an error and leave the file untouched. | FR-006, AC-D8 |
| Q-019 | Normalization fidelity | Keep headings, paragraphs, lists, links and code blocks. Tables may be flattened. Drop Confluence macros, images and mentions, with a note in the document. | FR-005, AC-D9 |
| Q-020 | Coverage gaps | Record them as derived criteria AC-D1 onward, in this document only. AC-007 is a minimum test list. | AC-D1 to AC-D11, NFR-003 |
| Q-021 | Validating the optional timeout | An invalid value fails validation. The valid range is 1 to 300 seconds inclusive. The default is 30. | FR-001, C-5, AC-D6 |

## Open Clarification Questions
None.

## Notes
- **Q-012:** Q-012 is missing from the KAN-4 source story and is not applicable to the current implementation (accepted under Q-014). Nothing in Jira shows that it was formally withdrawn.
- **Embedded instructions:** No instructions aimed at this agent were found in the retrieved content. The issue contains directives for downstream stages, which are recorded as constraints only:
  - Architecture defines how a valid document is recognized (Q-001).
  - The technology choice is "subject to Architecture Agent review" (C-1).
  - Architecture sets the credential variable names (Q-007).
- **Decisions outside Jira:** The decisions for Q-014 to Q-021 and the AC-D criteria exist only in this document. Jira hasn't been updated, because this stage is read-only for Atlassian. Mirroring them into KAN-4 is up to the humans.
- **Comments:** KAN-4 has no comments.
- **Filename wording:** FR-005 names `project-documentation.md`, and Q-008 makes the output path configurable. This document treats Q-008 as refining FR-005, not contradicting it.
- **Details left to Architecture.** These were found during the revision. None of them blocks approval, and none needs a new requirement:
  - **(a) Order of the non-DocSync check (AC-D8):** Q-018 doesn't say whether the check runs before or after sources are retrieved, or which exit code a refusal returns. The Q-017 codes describe source outcomes only.
  - **(b) Matching the "Acceptance criteria" heading (AC-D10):** Q-015 doesn't define the matching rules, such as case sensitivity, heading level, or whether a bold label paragraph counts as a heading. The KAN-4 description itself labels its criteria with bold text, not a heading.
  - **(c) Rich content in Jira descriptions (AC-D9):** Q-019 names Confluence macros, images and mentions. It doesn't say how mentions and media in the Jira description should be treated.
  - **(d) Non-integer timeouts (AC-D6):** Q-021 doesn't say whether a value like 2.5 is valid.

  If Architecture resolves any of these by changing observable behaviour beyond the accepted answers, it should go back to the human.
- **No design or implementation decisions are made in this document.**
