#!/usr/bin/env bash
# update.sh — git pull + sync-agents.sh. Alvo ideal de cron.
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$AIS_HOME"
# Nunca bloquear pedindo credencial (rodamos sem terminal, via cron/launchd).
export GIT_TERMINAL_PROMPT=0
echo "[ai-standards update] $(date)"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git pull --ff-only --quiet && echo "  ✓ git pull" || echo "  ! git pull falhou (offline ou conflito)"
else
  echo "  ! $AIS_HOME não é um repo git — pulando pull"
fi
"$AIS_HOME/bin/sync-agents.sh"
