#!/usr/bin/env bash
# Create a Git feature branch and its RaviOS development documentation scaffold.
set -Eeuo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PROJECT_ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null)" || {
  echo "ERROR: this script must be run from inside a Git repository." >&2
  exit 1
}

usage() {
  cat <<'USAGE'
Usage:
  scripts/development/create-branch.sh <branch-name> [--base <ref>]

Examples:
  scripts/development/create-branch.sh feature/vulkan-runtime
  scripts/development/create-branch.sh feature/vulkan-runtime --base linux-host-development

The script requires a clean working tree, creates and switches to the new branch,
and generates its documentation under docs/development/branches/.
USAGE
}

BRANCH_NAME=""
BASE_REF=""
while (($#)); do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --base)
      [[ $# -ge 2 && -n "$2" ]] || { echo "ERROR: --base requires a Git ref." >&2; exit 2; }
      BASE_REF="$2"; shift 2 ;;
    --*) echo "ERROR: unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)
      [[ -z "$BRANCH_NAME" ]] || { echo "ERROR: only one branch name may be supplied." >&2; exit 2; }
      BRANCH_NAME="$1"; shift ;;
  esac
done

[[ -n "$BRANCH_NAME" ]] || { usage >&2; exit 2; }
git check-ref-format --branch "$BRANCH_NAME" >/dev/null 2>&1 || {
  echo "ERROR: invalid Git branch name: $BRANCH_NAME" >&2; exit 2;
}

cd "$PROJECT_ROOT"
if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
  echo "ERROR: working tree is not clean. Commit or stash changes before creating a branch." >&2
  git status --short >&2
  exit 1
fi

if git show-ref --verify --quiet "refs/heads/$BRANCH_NAME"; then
  echo "ERROR: local branch already exists: $BRANCH_NAME" >&2; exit 1
fi

# Keep paths readable while detecting collisions instead of overwriting another branch's docs.
BRANCH_SLUG="$(printf '%s' "$BRANCH_NAME" | sed -E 's#[/._]+#-#g; s/[^A-Za-z0-9-]+/-/g; s/-+/-/g; s/^-|-$//g' | tr '[:upper:]' '[:lower:]')"
[[ -n "$BRANCH_SLUG" ]] || { echo "ERROR: could not derive a documentation slug." >&2; exit 1; }
DOCS_ROOT="$PROJECT_ROOT/docs/development/branches"
BRANCH_DOCS="$DOCS_ROOT/$BRANCH_SLUG"
if [[ -e "$BRANCH_DOCS" ]]; then
  echo "ERROR: documentation directory already exists: ${BRANCH_DOCS#$PROJECT_ROOT/}" >&2
  echo "Refusing to overwrite existing branch documentation." >&2
  exit 1
fi

TEMPLATE_DIR="$SCRIPT_DIR/templates/branch"
for template in README.md change-record.md worklog.md commits-README.md evidence-README.md; do
  [[ -f "$TEMPLATE_DIR/$template" ]] || { echo "ERROR: missing template: $TEMPLATE_DIR/$template" >&2; exit 1; }
done

if [[ -n "$BASE_REF" ]]; then
  git rev-parse --verify --quiet "$BASE_REF^{commit}" >/dev/null || {
    echo "ERROR: base ref does not resolve to a commit: $BASE_REF" >&2; exit 1;
  }
fi
BASE_COMMIT="$(git rev-parse --short=12 "${BASE_REF:-HEAD}")"
CREATED_AT="$(date '+%Y-%m-%d %H:%M:%S %z')"
BASE_LABEL="${BASE_REF:-$(git branch --show-current)}"

if [[ -n "$BASE_REF" ]]; then
  git switch -c "$BRANCH_NAME" "$BASE_REF"
else
  git switch -c "$BRANCH_NAME"
fi

mkdir -p "$BRANCH_DOCS/commits" "$BRANCH_DOCS/evidence"
export BRANCH_NAME BRANCH_SLUG BASE_LABEL BASE_COMMIT CREATED_AT

escape_sed_replacement() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//&/\\&}"
  value="${value//|/\\|}"
  printf '%s' "$value"
}

render_template() {
  local source="$1" destination="$2"
  local branch_name branch_slug base_ref base_commit created_at
  branch_name="$(escape_sed_replacement "$BRANCH_NAME")"
  branch_slug="$(escape_sed_replacement "$BRANCH_SLUG")"
  base_ref="$(escape_sed_replacement "$BASE_LABEL")"
  base_commit="$(escape_sed_replacement "$BASE_COMMIT")"
  created_at="$(escape_sed_replacement "$CREATED_AT")"
  sed \
    -e "s|@@BRANCH_NAME@@|$branch_name|g" \
    -e "s|@@BRANCH_SLUG@@|$branch_slug|g" \
    -e "s|@@BASE_REF@@|$base_ref|g" \
    -e "s|@@BASE_COMMIT@@|$base_commit|g" \
    -e "s|@@CREATED_AT@@|$created_at|g" \
    "$source" > "$destination"
}

render_template "$TEMPLATE_DIR/README.md" "$BRANCH_DOCS/README.md"
render_template "$TEMPLATE_DIR/change-record.md" "$BRANCH_DOCS/change-record.md"
render_template "$TEMPLATE_DIR/worklog.md" "$BRANCH_DOCS/worklog.md"
render_template "$TEMPLATE_DIR/commits-README.md" "$BRANCH_DOCS/commits/README.md"
render_template "$TEMPLATE_DIR/evidence-README.md" "$BRANCH_DOCS/evidence/README.md"

printf '\nCreated branch: %s\n' "$BRANCH_NAME"
printf 'Documentation:  %s\n' "${BRANCH_DOCS#$PROJECT_ROOT/}"
printf 'Base:           %s (%s)\n' "$BASE_LABEL" "$BASE_COMMIT"
printf '\nNext steps:\n'
printf '  1. Complete %s/README.md and change-record.md.\n' "${BRANCH_DOCS#$PROJECT_ROOT/}"
printf '  2. Keep worklog.md updated as work progresses.\n'
printf '  3. Use scripts/development/create-commit-record.sh for each meaningful commit.\n'
printf '  4. Follow the review and merge guidance in docs/development/workflow.md.\n'
printf '\nThe generated documentation is not committed automatically.\n'
