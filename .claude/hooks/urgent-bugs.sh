#!/usr/bin/env bash
set -euo pipefail

project="${CLAUDE_PROJECT_DIR:-$PWD}"
if ! python3 "$project/scripts/lib/urgent_bugs.py" 2>/dev/null; then
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"Urgent-bug check could not run: RuntimeError. Check docs/bugs for open P0/P1 by hand."}}'
fi
