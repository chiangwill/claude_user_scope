#!/usr/bin/env bash
# SessionStart hook: nag when the dotclaude repo, or a sibling dotfiles repo,
# is out of sync with its remote — the most common reason machines drift.
#
# Repo location self-locates from this script, so any clone path/depth works;
# dotfiles is expected next to it (e.g. ~/will/dotclaude + ~/will/dotfiles).
#
# Triggers when:
#   - the repo's .git exists
#   - working tree dirty, OR ahead of upstream (unpushed), OR behind upstream
#     (not pulled; needs a fetch, done at most once per interval)
#   - last nag was >24h ago

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${DOTCLAUDE_REPO:-$(dirname "$SCRIPT_DIR")}"
NAG_FILE="$HOME/.claude/.last-dotclaude-nag"
FETCH_FILE="$HOME/.claude/.last-dotclaude-fetch"
NAG_INTERVAL_HOURS="${DOTCLAUDE_NAG_INTERVAL_HOURS:-24}"
REPOS=("$REPO" "$(dirname "$REPO")/dotfiles")

[[ -d "$REPO/.git" ]] || exit 0

older_than_interval() {
  [[ -f "$1" ]] || return 0
  local now last
  now=$(date +%s)
  last=$(stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || echo 0)
  (( now - last >= NAG_INTERVAL_HOURS * 3600 ))
}

older_than_interval "$NAG_FILE" || exit 0

# BatchMode + short timeout: never prompt or hang session start on network.
do_fetch=0
if older_than_interval "$FETCH_FILE"; then
  do_fetch=1
  touch "$FETCH_FILE"
fi

nagged=0
for repo in "${REPOS[@]}"; do
  [[ -d "$repo/.git" ]] || continue
  if (( do_fetch )); then
    GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=3" \
      git -C "$repo" fetch --quiet 2>/dev/null || true
  fi

  dirty_count=$(git -C "$repo" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  ahead_count=$(git -C "$repo" rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)
  behind_count=$(git -C "$repo" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)

  if [[ "$dirty_count" -eq 0 && "$ahead_count" -eq 0 && "$behind_count" -eq 0 ]]; then
    continue
  fi

  nagged=1
  echo "📦 $repo out of sync:"
  [[ "$dirty_count" -gt 0 ]] && echo "   - $dirty_count uncommitted file(s)"
  [[ "$ahead_count" -gt 0 ]] && echo "   - $ahead_count unpushed commit(s): commit + push so other machines see them"
  [[ "$behind_count" -gt 0 ]] && echo "   - $behind_count commit(s) behind remote: git -C $repo pull"
done

(( nagged )) && touch "$NAG_FILE"
exit 0
