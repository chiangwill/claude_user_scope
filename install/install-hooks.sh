#!/usr/bin/env bash
# Idempotent installer for hooks managed by this repo.
# Patches ~/.claude/settings.json to wire up hooks whose absolute paths
# depend on the local machine (node binary, user $HOME), and sets statusLine
# to the repo's statusline.sh (symlinked by bootstrap.sh).
#
# Run after bootstrap.sh, or any time after adding a new hook entry below.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CLAUDE_DIR/settings.json"

log()  { printf '\033[1;34m[install-hooks]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

command -v jq >/dev/null 2>&1 || die "jq not installed (brew install jq)"
[[ -f "$SETTINGS" ]] || die "missing $SETTINGS — run Claude Code at least once first"

# Resolve node binary. Prefer nvm's current, fall back to PATH.
if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
  # shellcheck disable=SC1091
  . "$HOME/.nvm/nvm.sh"
fi
NODE_BIN="$(command -v node || true)"
[[ -n "$NODE_BIN" ]] || die "node not found in PATH"

backup() {
  cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
}

# Add a PreToolUse hook entry for a given matcher and script.
# Idempotent: skips if any existing entry for matcher already references the script.
add_pretooluse_hook() {
  local matcher="$1" script="$2" timeout="${3:-5}"
  local cmd="\"$NODE_BIN\" \"$script\""

  if jq -e --arg m "$matcher" --arg s "$script" '
    (.hooks.PreToolUse // [])
    | map(select(.matcher == $m))
    | map(.hooks[]?.command // "")
    | flatten
    | any(. | contains($s))
  ' "$SETTINGS" >/dev/null; then
    log "PreToolUse[$matcher] already wired to $(basename "$script") — skip"
    return 0
  fi

  backup
  local tmp
  tmp="$(mktemp)"
  jq --arg m "$matcher" --arg cmd "$cmd" --argjson timeout "$timeout" '
    .hooks = (.hooks // {})
    | .hooks.PreToolUse = (.hooks.PreToolUse // [])
    | .hooks.PreToolUse += [{
        matcher: $m,
        hooks: [{ type: "command", command: $cmd, timeout: $timeout }]
      }]
  ' "$SETTINGS" > "$tmp"
  mv "$tmp" "$SETTINGS"
  log "Added PreToolUse[$matcher] → $(basename "$script")"
}

# Add a SessionStart hook (no matcher — fires on every session start).
# Idempotent: skips if any existing SessionStart entry already references the script.
add_sessionstart_hook() {
  local script="$1" timeout="${2:-5}" status_msg="${3:-}"
  local cmd
  case "$script" in
    *.js) cmd="\"$NODE_BIN\" \"$script\"" ;;
    *)    cmd="bash \"$script\"" ;;
  esac

  if jq -e --arg s "$script" '
    (.hooks.SessionStart // [])
    | map(.hooks[]?.command // "")
    | flatten
    | any(. | contains($s))
  ' "$SETTINGS" >/dev/null; then
    log "SessionStart already wired to $(basename "$script") — skip"
    return 0
  fi

  backup
  local tmp
  tmp="$(mktemp)"
  jq --arg cmd "$cmd" --argjson timeout "$timeout" --arg msg "$status_msg" '
    .hooks = (.hooks // {})
    | .hooks.SessionStart = (.hooks.SessionStart // [])
    | .hooks.SessionStart += [{
        hooks: [
          (
            { type: "command", command: $cmd, timeout: $timeout }
            + (if $msg == "" then {} else { statusMessage: $msg } end)
          )
        ]
      }]
  ' "$SETTINGS" > "$tmp"
  mv "$tmp" "$SETTINGS"
  log "Added SessionStart → $(basename "$script")"
}

# Merge portable permissions.<key> patterns into ~/.claude/settings.local.json.
# Idempotent (union, drops duplicates). Lines starting with # and blank lines
# in the source file are ignored.
# Usage: merge_permissions <allow|deny> [list-file]
merge_permissions() {
  local key="$1"
  local list="${2:-$REPO_DIR/install/permissions-$key.txt}"
  local local_settings="$CLAUDE_DIR/settings.local.json"

  [[ -f "$list" ]] || { log "no $list — skip"; return 0; }

  local json_array
  json_array=$(grep -Ev '^\s*(#|$)' "$list" | jq -R -s 'split("\n") | map(select(length > 0))')
  if [[ -z "$json_array" || "$json_array" == "[]" ]]; then
    log "$(basename "$list") empty — skip"
    return 0
  fi

  if [[ ! -f "$local_settings" ]]; then
    echo '{"permissions":{}}' > "$local_settings"
  fi

  local missing
  missing=$(jq -r --arg k "$key" --argjson new "$json_array" '
    ($new - (.permissions[$k] // [])) | length
  ' "$local_settings")

  if [[ "$missing" -eq 0 ]]; then
    log "permissions.$key already contains all patterns from $(basename "$list") — skip"
    return 0
  fi

  cp "$local_settings" "$local_settings.bak.$(date +%s)"
  local tmp
  tmp="$(mktemp)"
  jq --arg k "$key" --argjson new "$json_array" '
    .permissions = (.permissions // {})
    | .permissions[$k] = ((.permissions[$k] // []) + $new | unique)
  ' "$local_settings" > "$tmp"

  if [[ -s "$tmp" ]] && jq -e . "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$local_settings"
    log "merged $missing pattern(s) into permissions.$key"
  else
    rm -f "$tmp"
    warn "jq output invalid, settings.local.json untouched"
  fi
}

# Set statusLine only when absent, so a hand-tuned per-machine value survives.
set_statusline() {
  local cmd="bash ~/.claude/statusline.sh"
  if jq -e '.statusLine' "$SETTINGS" >/dev/null; then
    log "statusLine already set — skip"
    return 0
  fi
  backup
  local tmp
  tmp="$(mktemp)"
  jq --arg cmd "$cmd" '.statusLine = { type: "command", command: $cmd }' "$SETTINGS" > "$tmp"
  mv "$tmp" "$SETTINGS"
  log "Set statusLine → statusline.sh"
}

# ---------- Hooks managed by this repo ----------

# Self-heal must run first so a stale node path gets fixed before any
# node-based hook in this repo executes (effect lands on next session).
add_sessionstart_hook "$REPO_DIR/hooks/selfheal-hook-paths.sh" 5 "Healing hook paths..."
add_sessionstart_hook "$REPO_DIR/hooks/dotclaude-nag.sh"        5 "Checking dotclaude sync..."

# ---------- Status line ----------
set_statusline

# ---------- Permissions managed by this repo ----------
merge_permissions allow
merge_permissions deny

# Apply selfheal now (mods plugin dirs, node paths) instead of waiting for the first session.
bash "$REPO_DIR/hooks/selfheal-hook-paths.sh"

log "Done. Restart Claude Code session for changes to take effect."
