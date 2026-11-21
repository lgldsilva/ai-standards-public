#!/usr/bin/env bash
# update.sh — brings this machine's standards up to date, then sync-agents.sh.
# Ideal cron/launchd/systemd target.
#   git clone (Gitea reachable)  → git pull --ff-only
#   relay bundle (no .git)       → ai-auth setup --update: every bundle
#                                  (ai-standards, dotfiles-scripts…), tools and
#                                  steps of setup/manifest, through the relay
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# Schedulers start with a bare PATH; ai-auth and the tools setup installs live here.
export PATH="$HOME/.local/bin:$PATH"

trim_log() {
  # Self-trim the update log so it does not grow unbounded across cron runs.
  # The caller (launchd/cron) appends to this file; trim IN PLACE (same inode)
  # so an already-open append fd stays valid. Keep the tail past 128 KiB.
  local log="${AI_STANDARDS_LOG:-$AIS_HOME/update.log}" tmp
  if [ -f "$log" ] && [ "$(wc -c < "$log" 2>/dev/null || echo 0)" -gt 131072 ]; then
    tmp="$(mktemp 2>/dev/null || true)"
    if [ -n "$tmp" ] && tail -n 1500 "$log" > "$tmp" 2>/dev/null; then
      cat "$tmp" > "$log" 2>/dev/null || true
      rm -f "$tmp"
    fi
  fi
}

# One function, parsed whole before it runs: `ai-auth setup --update` may
# rewrite this very file mid-run.
main() {
  trim_log
  cd "$AIS_HOME"
  # Never block asking for credentials (runs headless, via cron/launchd).
  export GIT_TERMINAL_PROMPT=0
  update_failed=0
  echo "[ai-standards update] $(date)"
  # .git here, not "inside some work tree": a bundle under a git-tracked
  # $HOME must not pull the home repo
  if [ -e "$AIS_HOME/.git" ]; then
    git -c pull.rebase=false pull --ff-only --quiet && echo "  ✓ git pull" || { echo "  ! git pull failed (offline or conflict)"; update_failed=1; }
  elif command -v ai-auth >/dev/null 2>&1; then
    echo "  → ai-auth setup --update (relay bundles)"
    ai-auth setup --update </dev/null || { echo "  ! ai-auth setup --update failed (offline or relay login missing)"; update_failed=1; }
  else
    echo "  ! $AIS_HOME is not a git repo and ai-auth is missing — nothing to update from"
    update_failed=1
  fi
  # GPT-7 fix: sync resync runs offline-safe, but an update failure is reported
  # separately and reflects in the exit code (cron/launchd logs show it).
  "$AIS_HOME/bin/sync-agents.sh" || update_failed=1
  exit "$update_failed"
}

main "$@"
