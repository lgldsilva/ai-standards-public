#!/usr/bin/env bash
# install-schedule.sh — schedules update.sh (git pull + sync) periodically.
# macOS → launchd (LaunchAgent)   |   Linux/WSL/Git Bash → cron
#
# Usage:  install-schedule.sh [when]
#   when = daily (default) | weekly | hourly | <N>m | <N>h | off
#   daily/weekly time: env AIS_SCHEDULE_HOUR (0-23, default 3), AIS_SCHEDULE_WEEKDAY (0=sun, default 0)
# Examples:  install-schedule.sh daily   |   weekly   |   6h   |   30m   |   off
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
LOG="$HOME/.config/ai-standards/update.log"
LABEL="com.tester.ai-standards-update"
TAG="# ai-standards-update"
spec="${1:-daily}"
HOUR="${AIS_SCHEDULE_HOUR:-3}"
WDAY="${AIS_SCHEDULE_WEEKDAY:-0}"

# Define KIND (off|interval|calendar) and corresponding fields (SECS / HOUR+MIN+[WDAY]) + CRON + DESC.
KIND=""; SECS=""; CRON=""; DESC=""
case "$spec" in
  off)    KIND=off ;;
  daily)  KIND=calendar; CRON="0 $HOUR * * *";   DESC="daily at ${HOUR}h" ;;
  weekly) KIND=calendar; CRON="0 $HOUR * * $WDAY"; DESC="weekly (day $WDAY) at ${HOUR}h"; CAL_WDAY="$WDAY" ;;
  hourly) KIND=interval; SECS=3600; CRON="0 * * * *"; DESC="every hour" ;;
  *m)     n="${spec%m}"; [ "$n" -gt 0 ] 2>/dev/null || { echo "invalid interval: $spec"; exit 2; }
          KIND=interval; SECS=$((n*60));   CRON="*/$n * * * *"; DESC="every ${n} min" ;;
  *h)     n="${spec%h}"; [ "$n" -gt 0 ] 2>/dev/null || { echo "invalid interval: $spec"; exit 2; }
          KIND=interval; SECS=$((n*3600)); CRON="0 */$n * * *"; DESC="every ${n}h" ;;
  *[!0-9]*) echo "invalid spec: '$spec' (use: daily | weekly | hourly | <N>m | <N>h | off)"; exit 2 ;;
  *)      n="$spec"; KIND=interval; SECS=$((n*60)); CRON="*/$n * * * *"; DESC="every ${n} min (backward compat)" ;;
esac

install_launchd() {
  local plist="$HOME/Library/LaunchAgents/$LABEL.plist"
  if [ "$KIND" = "off" ]; then
    launchctl unload "$plist" 2>/dev/null || true; rm -f "$plist"
    echo "launchd schedule removed."; return 0
  fi
  mkdir -p "$HOME/Library/LaunchAgents"
  local sched
  if [ "$KIND" = "interval" ]; then
    sched="  <key>StartInterval</key><integer>$SECS</integer>"
  else
    sched="  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>$HOUR</integer><key>Minute</key><integer>0</integer>"
    [ "$spec" = "weekly" ] && sched="$sched<key>Weekday</key><integer>$CAL_WDAY</integer>"
    sched="$sched</dict>"
  fi
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$AIS_HOME/bin/update.sh</string></array>
$sched
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
PLIST
  launchctl unload "$plist" 2>/dev/null || true
  launchctl load "$plist"
  echo "✓ scheduled via launchd: update.sh $DESC"
}

install_cron() {
  command -v crontab >/dev/null 2>&1 || { echo "crontab unavailable — schedule $AIS_HOME/bin/update.sh manually."; return 0; }
  local current; current="$(crontab -l 2>/dev/null | grep -vF "$TAG" || true)"
  if [ "$KIND" = "off" ]; then
    printf '%s\n' "$current" | crontab - 2>/dev/null || true
    echo "cron schedule removed."; return 0
  fi
  { printf '%s\n' "$current"; echo "$CRON $AIS_HOME/bin/update.sh >> $LOG 2>&1 $TAG"; } | crontab -
  echo "✓ scheduled via cron: update.sh $DESC"
}

case "$(uname -s)" in
  Darwin) install_launchd ;;
  *)      install_cron ;;
esac
