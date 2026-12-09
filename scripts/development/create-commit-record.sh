#!/usr/bin/env bash
# Generate a documentation record for a meaningful commit on the current branch.
set -Eeuo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PROJECT_ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null)" || {
  echo "ERROR: this script must be run from inside a Git repository." >&2
  exit 1
}

usage() {
  cat <<'USAGE'
Usage:
  scripts/development/create-commit-record.sh "Commit title"

Example:
  scripts/development/create-commit-record.sh "Add Vulkan kernel configuration"

Run after making the change and before committing it. The generated record is
intended to be reviewed, completed, and committed together with the change.
USAGE
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
TITLE="${1:-}"
[[ -n "$TITLE" ]] || { echo "ERROR: provide a concise commit title." >&2; usage >&2; exit 2; }
[[ $# -eq 1 ]] || { echo "ERROR: provide the title as one quoted argument." >&2; exit 2; }

cd "$PROJECT_ROOT"
BRANCH_NAME="$(git branch --show-current)"
[[ -n "$BRANCH_NAME" ]] || { echo "ERROR: detached HEAD; switch to a development branch first." >&2; exit 1; }

BRANCH_SLUG="$(printf '%s' "$BRANCH_NAME" | sed -E 's#[/._]+#-#g; s/[^A-Za-z0-9-]+/-/g; s/-+/-/g; s/^-|-$//g' | tr '[:upper:]' '[:lower:]')"
BRANCH_DOCS="$PROJECT_ROOT/docs/development/branches/$BRANCH_SLUG"
[[ -d "$BRANCH_DOCS" ]] || {
  echo "ERROR: branch documentation not found: ${BRANCH_DOCS#$PROJECT_ROOT/}" >&2
  echo "Create the branch using scripts/development/create-branch.sh first." >&2
  exit 1
}

COMMIT_DIR="$BRANCH_DOCS/commits"
mkdir -p "$COMMIT_DIR"
shopt -s nullglob
existing=("$COMMIT_DIR"/[0-9][0-9][0-9][0-9]-*.md)

next=1
for file in "${existing[@]}"; do
  name="$(basename "$file")"
  number="${name%%-*}"
  if [[ "$number" =~ ^[0-9]{4}$ ]] && ((10#$number >= next)); then
    next=$((10#$number + 1))
  fi
done

slug="$(printf '%s' "$TITLE" | sed -E 's/[^A-Za-z0-9]+/-/g; s/-+/-/g; s/^-|-$//g' | tr '[:upper:]' '[:lower:]' | cut -c1-64)"
[[ -n "$slug" ]] || slug="commit"
record_name="$(printf '%04d' "$next")-$slug.md"
record_path="$COMMIT_DIR/$record_name"
if [[ -e "$record_path" ]]; then
  echo "ERROR: record already exists: ${record_path#$PROJECT_ROOT/}" >&2; exit 1
fi

DATE="$(date '+%Y-%m-%d %H:%M:%S %z')"
PARENT_COMMIT="$(git rev-parse --short=12 HEAD)"
STATUS_LINES="$(git status --short --untracked-files=all || true)"
[[ -n "$STATUS_LINES" ]] || STATUS_LINES="(No working-tree changes detected. If this record documents a planned commit, add the implementation before completing it.)"

TEMPLATE="$SCRIPT_DIR/templates/commit/commit-record.md"
[[ -f "$TEMPLATE" ]] || { echo "ERROR: missing template: $TEMPLATE" >&2; exit 1; }

escape_sed_replacement() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//&/\\&}"
  value="${value//|/\\|}"
  printf '%s' "$value"
}

safe_title="$(escape_sed_replacement "$TITLE")"
safe_branch="$(escape_sed_replacement "$BRANCH_NAME")"
safe_date="$(escape_sed_replacement "$DATE")"
safe_parent="$(escape_sed_replacement "$PARENT_COMMIT")"
sed \
  -e "s|@@RECORD_TITLE@@|$safe_title|g" \
  -e "s|@@BRANCH_NAME@@|$safe_branch|g" \
  -e "s|@@DATE@@|$safe_date|g" \
  -e "s|@@PARENT_COMMIT@@|$safe_parent|g" \
  "$TEMPLATE" > "$record_path"

{
  printf '\n## Working-tree snapshot at record creation\n\n'
  printf '```text\n%s\n```\n' "$STATUS_LINES"
} >> "$record_path"

printf 'Created commit record: %s\n' "${record_path#$PROJECT_ROOT/}"
printf 'Sequence:             %04d\n' "$next"
printf 'Branch:               %s\n' "$BRANCH_NAME"
printf 'Parent commit:        %s\n' "$PARENT_COMMIT"
printf '\nComplete the record before committing. The final commit hash is optional and may be added later.\n'
