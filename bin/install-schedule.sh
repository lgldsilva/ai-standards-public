#!/usr/bin/env bash
# install-schedule.sh — agenda update.sh (git pull + sync) periodicamente.
# macOS  → launchd (LaunchAgent)   |   Linux/WSL/Git Bash → cron
# Idempotente.  install-schedule.sh [intervalo_min]  (default 30)  |  install-schedule.sh off
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
LOG="$HOME/.config/ai-standards/update.log"
LABEL="com.tester.ai-standards-update"
TAG="# ai-standards-update"
arg="${1:-30}"

install_launchd() {
  local plist="$HOME/Library/LaunchAgents/$LABEL.plist"
  if [ "$arg" = "off" ]; then
    launchctl unload "$plist" 2>/dev/null || true
    rm -f "$plist"; echo "agendamento launchd removido."; return 0
  fi
  local secs=$(( arg * 60 ))
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$AIS_HOME/bin/update.sh</string></array>
  <key>StartInterval</key><integer>$secs</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
PLIST
  launchctl unload "$plist" 2>/dev/null || true
  launchctl load "$plist"
  echo "✓ agendado via launchd: update.sh a cada ${arg} min ($plist)"
}

install_cron() {
  command -v crontab >/dev/null 2>&1 || { echo "crontab indisponível — agende $AIS_HOME/bin/update.sh manualmente."; return 0; }
  local current; current="$(crontab -l 2>/dev/null | grep -vF "$TAG" || true)"
  if [ "$arg" = "off" ]; then
    printf '%s\n' "$current" | crontab - 2>/dev/null || true
    echo "agendamento cron removido."; return 0
  fi
  { printf '%s\n' "$current"; echo "*/$arg * * * * $AIS_HOME/bin/update.sh >> $LOG 2>&1 $TAG"; } | crontab -
  echo "✓ agendado via cron: update.sh a cada ${arg} min"
}

case "$(uname -s)" in
  Darwin) install_launchd ;;
  *)      install_cron ;;
esac
