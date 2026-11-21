#!/usr/bin/env bash
# PostToolUse hook: format the file Claude just wrote or edited.
# Lint errors that cannot be fixed automatically are sent back to Claude (exit 2).
set -uo pipefail

file=$(python3 -c 'import json, sys; print(json.load(sys.stdin).get("tool_input", {}).get("file_path", ""))')
[[ -f "$file" ]] || exit 0

root="$(cd "$(dirname "$0")/../.." && pwd)"

case "$file" in
  "$root"/backend/*.py)
    cd "$root/backend" || exit 0
    uv run --quiet ruff format --quiet "$file"
    if ! output=$(uv run --quiet ruff check --fix --quiet "$file" 2>&1); then
      echo "ruff found issues it could not fix in $file:" >&2
      echo "$output" >&2
      exit 2
    fi
    ;;
  "$root"/apple/*.swift)
    xcrun swift-format format -i "$file"
    ;;
esac
exit 0
