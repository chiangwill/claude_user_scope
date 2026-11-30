#!/usr/bin/env bash
# Stop hook: block the agent from finishing while bin/agent-check fails, in
# repos that opted in with a `.harden` file at their root. Exit 2 feeds the
# failures back to the agent, which keeps working until checks pass.
#
# Gives up after MAX_BLOCKS consecutive blocks in one session so a check the
# agent cannot fix doesn't loop forever; the counter resets on a pass.

set -euo pipefail

MAX_BLOCKS="${AGENT_CHECK_MAX_BLOCKS:-3}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$(dirname "$SCRIPT_DIR")/bin/agent-check"

command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
session="$(jq -r '.session_id // "unknown"' <<<"$input")"
[[ -n "$cwd" && -d "$cwd" ]] || exit 0

root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || exit 0
[[ -f "$root/.harden" ]] || exit 0

counter="${TMPDIR:-/tmp}/claude-agent-check-$session"
if output="$(cd "$root" && "$CHECK" 2>&1)"; then
  rm -f "$counter"
  exit 0
fi

blocks=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
if (( blocks > MAX_BLOCKS )); then
  rm -f "$counter"
  exit 0
fi
echo "$blocks" > "$counter"

{
  echo "agent-check failed ($blocks/$MAX_BLOCKS). Fix the root cause; do not suppress the rule or add noqa/ignore unless it is a real false positive (then say so)."
  echo "$output"
} >&2
exit 2
