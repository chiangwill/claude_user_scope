#!/usr/bin/env bash
# SessionStart hook: heal machine-specific bits of settings.json silently.
#   1. env.CLAUDE_CODE_PLUGIN_DIRS = every mods/<name>/ in this repo without a
#      .off file, so mods load on any launch (plain `claude`, aliases, desktop)
#      instead of only via --plugin-dir. Repo path self-locates from this script.
#   2. permissions.{allow,deny,ask} in settings.local.json: union-merge the
#      patterns from install/permissions-<key>.txt (never removes entries).
#   3. Stop hook for agent-check-stop.sh (blocks finishing while checks fail in
#      repos with a .harden file), added once if missing.
#   4. ~/.claude/skills/<name> symlinks for repo skills that have none yet, so a
#      skill added on one machine shows up on the other after a pull.
#   5. Node binary path in hook commands, for "stale node path after nvm
#      upgrade / new machine". Only patches commands whose first quoted token
#      ends in "/node".
# Effect lands on the NEXT session start (settings for the current session are
# already loaded before any hook runs).

set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CLAUDE_DIR/settings.json"

[[ -f "$SETTINGS" ]] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
MODS_DIR="$REPO_DIR/mods"

sync_mod_dirs() {
  [[ -d "$MODS_DIR" ]] || return 0
  local dirs=() d want have tmp
  shopt -s nullglob
  for d in "$MODS_DIR"/*/; do
    d="${d%/}"
    [[ -f "$d/.claude-plugin/plugin.json" && ! -e "$d/.off" ]] && dirs+=("$d")
  done
  shopt -u nullglob
  want="$(IFS=:; echo "${dirs[*]-}")"
  have="$(jq -r '.env.CLAUDE_CODE_PLUGIN_DIRS // ""' "$SETTINGS")"
  [[ "$want" == "$have" ]] && return 0

  cp "$SETTINGS" "$SETTINGS.bak.selfheal.$(date +%s)"
  tmp="$(mktemp)"
  jq --arg v "$want" '
    if $v == "" then del(.env.CLAUDE_CODE_PLUGIN_DIRS)
    else .env = ((.env // {}) + { CLAUDE_CODE_PLUGIN_DIRS: $v }) end
  ' "$SETTINGS" > "$tmp"
  if [[ -s "$tmp" ]] && jq -e . "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$SETTINGS"
    echo "🔧 selfheal: mods → ${#dirs[@]} plugin dir(s) (effective next session)"
  else
    rm -f "$tmp"
    echo "⚠️  selfheal: jq output invalid, settings.json untouched" >&2
  fi
}

sync_mod_dirs

# Usage: merge_permissions <allow|deny|ask>
merge_permissions() {
  local key="$1"
  local list="$REPO_DIR/install/permissions-$key.txt"
  local local_settings="$CLAUDE_DIR/settings.local.json"
  local json_array missing tmp

  [[ -f "$list" ]] || return 0
  json_array=$(grep -Ev '^\s*(#|$)' "$list" | jq -R -s 'split("\n") | map(select(length > 0))')
  [[ "$json_array" == "[]" ]] && return 0
  [[ -f "$local_settings" ]] || echo '{"permissions":{}}' > "$local_settings"

  missing=$(jq -r --arg k "$key" --argjson new "$json_array" '
    ($new - (.permissions[$k] // [])) | length
  ' "$local_settings")
  [[ "$missing" -eq 0 ]] && return 0

  cp "$local_settings" "$local_settings.bak.selfheal.$(date +%s)"
  tmp="$(mktemp)"
  jq --arg k "$key" --argjson new "$json_array" '
    .permissions = (.permissions // {})
    | .permissions[$k] = ((.permissions[$k] // []) + $new | unique)
  ' "$local_settings" > "$tmp"
  if [[ -s "$tmp" ]] && jq -e . "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$local_settings"
    echo "🔧 selfheal: merged $missing pattern(s) into permissions.$key (effective next session)"
  else
    rm -f "$tmp"
    echo "⚠️  selfheal: jq output invalid, settings.local.json untouched" >&2
  fi
}

merge_permissions allow
merge_permissions deny
merge_permissions ask

ensure_stop_hook() {
  local script="$SCRIPT_DIR/agent-check-stop.sh" tmp
  [[ -f "$script" ]] || return 0
  jq -e --arg s "$script" '
    (.hooks.Stop // []) | map(.hooks[]?.command // "") | any(contains($s))
  ' "$SETTINGS" >/dev/null && return 0

  cp "$SETTINGS" "$SETTINGS.bak.selfheal.$(date +%s)"
  tmp="$(mktemp)"
  jq --arg cmd "bash \"$script\"" '
    .hooks = (.hooks // {})
    | .hooks.Stop = ((.hooks.Stop // []) + [{ hooks: [{ type: "command", command: $cmd, timeout: 180 }] }])
  ' "$SETTINGS" > "$tmp"
  if [[ -s "$tmp" ]] && jq -e . "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$SETTINGS"
    echo "🔧 selfheal: added agent-check Stop hook (effective next session)"
  else
    rm -f "$tmp"
    echo "⚠️  selfheal: jq output invalid, settings.json untouched" >&2
  fi
}

ensure_stop_hook

link_new_skills() {
  local d name added=()
  mkdir -p "$CLAUDE_DIR/skills"
  shopt -s nullglob
  for d in "$REPO_DIR"/skills/*/; do
    name="$(basename "$d")"
    [[ -e "$CLAUDE_DIR/skills/$name" || -L "$CLAUDE_DIR/skills/$name" ]] && continue
    ln -s "${d%/}" "$CLAUDE_DIR/skills/$name"
    added+=("$name")
  done
  shopt -u nullglob
  (( ${#added[@]} )) && echo "🔧 selfheal: linked skill(s): ${added[*]}"
  return 0
}

link_new_skills

# Resolve current node binary (nvm-aware)
if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
  # shellcheck disable=SC1091
  . "$HOME/.nvm/nvm.sh"
fi
NODE_BIN="$(command -v node || true)"
[[ -n "$NODE_BIN" ]] || exit 0

# Count hook commands whose embedded node path differs from current
STALE=$(jq -r --arg n "$NODE_BIN" '
  [.. | objects | (.command? // "") | select(. != "")]
  | map(select(test("^\"[^\"]+/node\"")))
  | map(capture("^\"(?<old>[^\"]+/node)\"") | .old)
  | map(select(. != $n))
  | length
' "$SETTINGS")

if [[ "$STALE" -eq 0 ]]; then
  exit 0
fi

# Patch atomically: backup → rewrite to tmp → mv
cp "$SETTINGS" "$SETTINGS.bak.selfheal.$(date +%s)"
TMP="$(mktemp)"
jq --arg n "$NODE_BIN" '
  walk(
    if type == "object" and ((.command? // "") | test("^\"[^\"]+/node\""))
    then .command |= sub("^\"[^\"]+/node\""; "\"" + $n + "\"")
    else .
    end
  )
' "$SETTINGS" > "$TMP"

# Validate result is non-empty JSON before clobbering
if [[ -s "$TMP" ]] && jq -e . "$TMP" >/dev/null 2>&1; then
  mv "$TMP" "$SETTINGS"
  echo "🔧 selfheal: patched $STALE hook command(s) → $NODE_BIN (effective next session)"
else
  rm -f "$TMP"
  echo "⚠️  selfheal: jq output invalid, settings.json untouched" >&2
fi
