#!/usr/bin/env bash
# install-schedule.sh — schedules update.sh periodically: git pull + sync on a
# clone, `ai-auth setup --update` (relay bundles) on a machine without git.
# macOS → launchd (LaunchAgent)  |  Linux → systemd --user timer, else cron
#
# Usage:  install-schedule.sh [--if-missing] [when]
#   when = daily (default) | weekly | hourly | <N>m | <N>h | off
#   --if-missing  leave an existing schedule alone (what `ai-auth setup` runs:
#                 it must not reload the launchd job that may be running it)
#   daily/weekly time: env AIS_SCHEDULE_HOUR (0-23, default 3), AIS_SCHEDULE_WEEKDAY (0=sun, default 0)
# Examples:  install-schedule.sh daily   |   weekly   |   6h   |   30m   |   off
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
LOG="$HOME/.config/ai-standards/update.log"
LABEL="com.tester.ai-standards-update"
TAG="# ai-standards-update"
UNIT="ai-standards-update"
SYSTEMD_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
OS="${AIS_SCHEDULE_OS:-$(uname -s)}"   # tests pin the platform
IF_MISSING=""
if [ "${1:-}" = --if-missing ]; then IF_MISSING=1; shift; fi
spec="${1:-daily}"
HOUR="${AIS_SCHEDULE_HOUR:-3}"
WDAY="${AIS_SCHEDULE_WEEKDAY:-0}"

# Define KIND (off|interval|calendar) and corresponding fields (SECS / HOUR+MIN+[WDAY]) + CRON + DESC.
KIND=""; SECS=""; CRON=""; DESC=""; CAL_WDAY=""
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

have_systemd_user() {
  command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1
}

cron_lines() { crontab -l 2>/dev/null || true; }

scheduled() { # 0 when this machine already has an update schedule
  case "$OS" in
    Darwin) [ -f "$HOME/Library/LaunchAgents/$LABEL.plist" ] ;;
    *) [ -f "$SYSTEMD_DIR/$UNIT.timer" ] || { command -v crontab >/dev/null 2>&1 && cron_lines | grep -qF "$TAG"; } ;;
  esac
}

install_launchd() {
  local plist="$HOME/Library/LaunchAgents/$LABEL.plist"
  if [ "$KIND" = "off" ]; then
    launchctl unload "$plist" 2>/dev/null || true; rm -f "$plist"
    echo "launchd schedule removed."; return 0
  fi
  mkdir -p "$HOME/Library/LaunchAgents"
  local sched ais_esc log_esc
  # GPT-8 fix: XML-escape interpolated paths (a '&' or '<' in $AIS_HOME/$LOG
  # would produce an invalid plist).
  ais_esc="$(printf '%s' "$AIS_HOME" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"
  log_esc="$(printf '%s' "$LOG" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"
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
  <array><string>/bin/bash</string><string>$ais_esc/bin/update.sh</string></array>
$sched
  <key>StandardOutPath</key><string>$log_esc</string>
  <key>StandardErrorPath</key><string>$log_esc</string>
</dict></plist>
PLIST
  launchctl unload "$plist" 2>/dev/null || true
  launchctl load "$plist"
  echo "✓ scheduled via launchd: update.sh $DESC"
}

remove_cron() {
  command -v crontab >/dev/null 2>&1 || return 0
  cron_lines | grep -qF "$TAG" || return 0
  cron_lines | grep -vF "$TAG" | crontab - 2>/dev/null || true
}

install_cron() {
  command -v crontab >/dev/null 2>&1 || { echo "crontab unavailable — schedule $AIS_HOME/bin/update.sh manually."; return 0; }
  if [ "$KIND" = "off" ]; then remove_cron; echo "cron schedule removed."; return 0; fi
  # GPT-8 fix: single-quote the path so spaces survive the cron field split.
  local esc_log="$(printf "%s" "$LOG" | sed "s/'/'\\\\''/g")"
  local esc_ais="$(printf "%s" "$AIS_HOME" | sed "s/'/'\\\\''/g")"
  { cron_lines | grep -vF "$TAG" || true; echo "$CRON '$esc_ais/bin/update.sh' >> '$esc_log' 2>&1 $TAG"; } | crontab -
  echo "✓ scheduled via cron: update.sh $DESC"
}

timer_spec() { # the [Timer] lines for KIND
  local days=(Sun Mon Tue Wed Thu Fri Sat)
  if [ "$KIND" = interval ]; then
    printf 'OnBootSec=5min\nOnUnitActiveSec=%ss\n' "$SECS"
  elif [ "$spec" = weekly ]; then
    printf 'OnCalendar=%s *-*-* %02d:00:00\nPersistent=true\n' "${days[$CAL_WDAY]}" "$HOUR"
  else
    printf 'OnCalendar=*-*-* %02d:00:00\nPersistent=true\n' "$HOUR"
  fi
}

install_systemd() {
  if [ "$KIND" = "off" ]; then
    systemctl --user disable --now "$UNIT.timer" >/dev/null 2>&1 || true
    rm -f "$SYSTEMD_DIR/$UNIT.service" "$SYSTEMD_DIR/$UNIT.timer"
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    echo "systemd timer removed."; return 0
  fi
  mkdir -p "$SYSTEMD_DIR" "$(dirname "$LOG")"
  # GPT-8 fix: systemd unit paths must be escaped (spaces → \x20, '%' → \x25,
  # '\' → '\\' first, so a literal backslash is not read as an escape introducer).
  # sed emits ONE backslash: 's/ /\\x20/g' in the shell → \x20 in the output.
  # Backslash rule: single-quoted BRE 's/\\/\\\\/g' = match ONE literal backslash,
  # replace with TWO (verified against a lone-\ input).
  sysd_esc() { printf "%s" "$1" | sed -e 's/\\/\\\\/g' -e 's/ /\\x20/g' -e 's/%/\\x25/g'; }
  local ais_sysd="$(sysd_esc "$AIS_HOME")" log_sysd="$(sysd_esc "$LOG")"
  printf '[Unit]\nDescription=ai-standards update (git pull or ai-auth setup --update)\n\n[Service]\nType=oneshot\nExecStart=/bin/bash %s/bin/update.sh\nStandardOutput=append:%s\nStandardError=append:%s\n' \
    "$ais_sysd" "$log_sysd" "$log_sysd" >"$SYSTEMD_DIR/$UNIT.service"
  { printf '[Unit]\nDescription=ai-standards update, %s\n\n[Timer]\n' "$DESC"; timer_spec; printf '\n[Install]\nWantedBy=timers.target\n'; } \
    >"$SYSTEMD_DIR/$UNIT.timer"
  systemctl --user daemon-reload && systemctl --user enable --now "$UNIT.timer" >/dev/null
  remove_cron   # one schedule only: a cron line from before would run it twice
  echo "✓ scheduled via systemd --user: update.sh $DESC"
  if command -v loginctl >/dev/null 2>&1 && [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" = no ]; then
    echo "  (no linger: the timer only runs while you are logged in — loginctl enable-linger $(id -un))"
  fi
}

if [ -n "$IF_MISSING" ] && [ "$KIND" != off ] && scheduled; then
  echo "✓ update already scheduled — left as is"
  exit 0
fi

case "$OS" in
  Darwin) install_launchd ;;
  *)
    if [ "$KIND" = off ]; then
      if command -v systemctl >/dev/null 2>&1; then install_systemd; fi
      install_cron
    elif have_systemd_user; then
      install_systemd
    else
      install_cron
    fi ;;
esac
