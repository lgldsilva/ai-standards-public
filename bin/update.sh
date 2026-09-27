#!/usr/bin/env bash
# update.sh — git pull + sync-agents.sh. Ideal cron target.
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# Self-trim the update log so it does not grow unbounded across cron runs.
# The caller (launchd/cron) appends to this file; trim IN PLACE (same inode)
# so an already-open append fd stays valid. Keep the tail past 128 KiB.
LOG="${AI_STANDARDS_LOG:-$AIS_HOME/update.log}"
if [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 131072 ]; then
  tmp="$(mktemp 2>/dev/null || true)"
  if [ -n "$tmp" ] && tail -n 1500 "$LOG" > "$tmp" 2>/dev/null; then
    cat "$tmp" > "$LOG" 2>/dev/null || true
    rm -f "$tmp"
  fi
fi

cd "$AIS_HOME"
# Never block asking for credentials (runs headless, via cron/launchd).
export GIT_TERMINAL_PROMPT=0
echo "[ai-standards update] $(date)"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -c pull.rebase=false pull --ff-only --quiet && echo "  ✓ git pull" || echo "  ! git pull failed (offline or conflict)"
else
  echo "  ! $AIS_HOME not a git repo — skipping pull"
fi
"$AIS_HOME/bin/sync-agents.sh"
