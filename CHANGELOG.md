# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- **DocSync (KAN-4):** a Windows PowerShell 5.1 command-line tool that combines GitHub
  repository metadata and the README, a Jira issue and a Confluence page into one deterministic
  Markdown document (`src/Sync-Documentation.ps1`, `src/DocSync/`).
  - Read-only access, with credentials from environment variables only.
  - Handles partial failures by keeping the previous section of a failed source.
  - Replaces the output file safely, and refuses to overwrite files that aren't DocSync
    documents.
  - Prints a JSON summary on stdout, with exit codes 0–3.
- Example configuration `docsync.config.example.json` (no credentials).
- Pester 5.7.1 test suite: 237 tests with mocked HTTP only (`tests/`).
- `.gitattributes` rule that keeps test fixtures byte-exact (`tests/fixtures/** -text`).
- The SDLC artifacts and approval history for KAN-4 (`docs/sdlc/KAN-4/`).

### Changed
- `README.md`: DocSync usage, credentials and scopes, exit codes, output-file behaviour, known
  limitations, and the updated project status.

### Known limitations
- Verified against mocked API responses only. Compatibility with the live GitHub, Jira and
  Confluence APIs is not yet verified.
