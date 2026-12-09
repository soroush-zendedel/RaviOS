#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage: $0 <base-commit> [output.zip]" >&2
  exit 2
fi
base_commit="$1"
shift
args=(create "$base_commit")
if [[ $# -eq 1 ]]; then args+=("$1"); fi
exec python3 "$SCRIPT_DIR/agent-delivery.py" "${args[@]}"
