#!/usr/bin/env bash
# Claude Code PreToolUse hook (Bash|PowerShell): block `git commit` when staged files
# contain likely credentials.
#   exit 0 -> allow
#   exit 2 -> block; stderr is shown to Claude
# Prints file names only, never matched values or environment variable values.
# Fails closed: if this script can't scan the staged files, it blocks the commit.

block() { echo "secret-scan: $1" >&2; exit 2; }

input=$(cat) || block "could not read hook input; commit blocked for safety."

# Only act on commands that invoke `git ... commit`. All other commands pass through.
printf '%s' "$input" | grep -Eq '(^|[^[:alnum:]_-])git[^"]*[[:space:]]commit([[:space:]]|\\|"|$)' || exit 0

# Require that content is staged before the commit runs, so it can be scanned.
# A combined `git add ... && git commit` or `git commit -a/--all` would stage files after this check.
if printf '%s' "$input" | grep -Eq '(^|[^[:alnum:]_-])git[^"]*[[:space:]]add[[:space:]]'; then
  block "run 'git add' as a separate command before 'git commit' so staged content can be scanned."
fi
if printf '%s' "$input" | grep -Eq 'commit[^"]*[[:space:]](-[[:alpha:]]*a[[:alpha:]]*|--all)([[:space:]]|\\|"|$)'; then
  block "'git commit -a/--all' is not allowed; stage files explicitly with 'git add' first."
fi

cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || block "cannot enter project directory; commit blocked."
top=$(git rev-parse --show-toplevel 2>/dev/null) || block "not a git repository or git unavailable; commit blocked."
cd "$top" || block "cannot enter repository root; commit blocked."

# git diff --quiet exits 0 = nothing staged, 1 = changes staged, other = error.
git diff --cached --quiet --diff-filter=d >/dev/null 2>&1
case $? in
  0) exit 0 ;;
  1) ;;
  *) block "could not inspect staged changes; commit blocked." ;;
esac

found=""
while IFS= read -r -d '' f; do
  # Scan the staged (index) version of each added/modified file. Binary files are skipped (-I).
  git grep --cached -l -I -i -E \
    -e 'gh[pousr]_[a-z0-9]{36,}' \
    -e 'github_pat_[a-z0-9_]{22,}' \
    -e 'akia[0-9a-z]{16}' \
    -e '-----begin[a-z ]*private key-----' \
    -e '(^|[^a-z0-9])sk-(ant-)?[a-z0-9_-]{20,}' \
    -e 'xox[abprs]-[a-z0-9-]{10,}' \
    -e 'bearer[[:space:]]+[a-z0-9._~+/=-]{20,}' \
    -e "(api[_-]?key|secret|token|passw(or)?d)[\"']?[[:space:]]*[:=][[:space:]]*[\"'][a-z0-9/+_.=-]{16,}[\"']" \
    -- ":(literal)$f" >/dev/null 2>&1
  rc=$?
  case $rc in
    0) found="$found
  - $f" ;;
    1) ;;  # no match
    *) block "scanner error (git grep exit $rc) on a staged file; commit blocked." ;;
  esac
done < <(git diff --cached --name-only --diff-filter=d -z 2>/dev/null)

if [ -n "$found" ]; then
  block "potential credential detected in staged file(s):$found
Remove the secret (use an environment variable reference instead), re-stage, and retry. Values are not shown."
fi
exit 0
