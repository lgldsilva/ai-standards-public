#!/usr/bin/env bash
# test-update-schedule.sh — keeping a machine updated without ssh:
#   1. install-schedule.sh, Linux with systemd --user: unit + timer
#      (calendar and interval), enable --now, a stale cron line removed;
#      --if-missing leaves an existing schedule alone; off removes it;
#   2. Linux without systemd: cron, --if-missing, off;
#   3. macOS: launchd plist; --if-missing does not reload the job;
#   4. update.sh: git clone → git pull; relay bundle (no .git) → ai-auth
#      setup --update; neither → clear message; sync-agents.sh always;
#   5. provision-remote.sh (relay): the saved login reaches the remote 0600
#      over stdin (never in argv), ai-auth install + setup --yes + schedule.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }
pass() { echo "  ✓ $1"; }

T="$(mktemp -d "${TMPDIR:-/tmp}/ais-sched.XXXXXX")"
trap 'rm -rf "$T"' EXIT
FB="$T/fakebin"; mkdir -p "$FB"
stub() { # $1=name $2=body (sh)
  printf '#!/bin/bash\n%s\n' "$2" >"$FB/$1"; chmod 755 "$FB/$1"
}
stub systemctl 'echo "$*" >>"$T_LOG/systemctl"; [ "$1 $2" = "--user show-environment" ] && [ -n "${NO_SYSTEMD:-}" ] && exit 1; exit 0'
stub crontab 'f="$T_LOG/crontab"; if [ "$1" = -l ]; then [ -f "$f" ] && cat "$f"; exit 0; fi; cat >"$f"'
stub launchctl 'echo "$*" >>"$T_LOG/launchctl"'
stub loginctl 'echo yes'
sched() { # runs install-schedule.sh in a fake HOME; extra env before the args
  env -u XDG_CONFIG_HOME HOME="$T/home" PATH="$FB:/usr/bin:/bin" T_LOG="$T/log" AIS_SCHEDULE_OS="${OSN:-Linux}" \
    ${NO_SYSTEMD:+NO_SYSTEMD=1} bash "$AIS_HOME/bin/install-schedule.sh" "$@" 2>&1
}
fresh() { rm -rf "${T:?}/home" "${T:?}/log"; mkdir -p "$T/home" "$T/log"; }
U="$T/home/.config/systemd/user"

# ── 1. systemd --user ────────────────────────────────────────────────────────
fresh
echo "0 3 * * * old/update.sh # ai-standards-update" >"$T/log/crontab"
out=$(sched daily) || fail "systemd daily: $out"
grep -q "systemd --user" <<<"$out" || fail "did not pick systemd: $out"
grep -qx 'OnCalendar=\*-\*-\* 03:00:00' "$U/ai-standards-update.timer" || fail "daily timer: $(cat "$U/ai-standards-update.timer")"
grep -q "ExecStart=/bin/bash $AIS_HOME/bin/update.sh" "$U/ai-standards-update.service" || fail "service ExecStart"
grep -q "enable --now ai-standards-update.timer" "$T/log/systemctl" || fail "timer not enabled"
grep -q ai-standards-update "$T/log/crontab" && fail "stale cron line kept next to the timer"
pass "systemd --user: timer diário habilitado, linha antiga do cron removida"

: >"$T/log/systemctl"
out=$(sched --if-missing daily) || fail "--if-missing: $out"
grep -q "already scheduled" <<<"$out" && ! grep -q enable "$T/log/systemctl" || fail "--if-missing touched the timer: $out"
out=$(sched 6h) || fail "6h: $out"
grep -qx 'OnUnitActiveSec=21600s' "$U/ai-standards-update.timer" || fail "interval timer: $(cat "$U/ai-standards-update.timer")"
AIS_SCHEDULE_WEEKDAY=1 sched weekly >/dev/null
grep -qx 'OnCalendar=Mon \*-\*-\* 03:00:00' "$U/ai-standards-update.timer" || fail "weekly timer: $(cat "$U/ai-standards-update.timer")"
sched off >/dev/null
[ ! -e "$U/ai-standards-update.timer" ] && grep -q "disable --now" "$T/log/systemctl" || fail "off did not remove the timer"
pass "--if-missing não mexe; intervalo, semanal e off"

# ── 2. cron fallback ─────────────────────────────────────────────────────────
fresh
out=$(NO_SYSTEMD=1 sched daily) || fail "cron: $out"
grep -q "via cron" <<<"$out" && grep -q "0 3 \* \* \* $AIS_HOME/bin/update.sh" "$T/log/crontab" || fail "cron line: $out"
out=$(NO_SYSTEMD=1 sched --if-missing hourly)
grep -q "already scheduled" <<<"$out" && grep -q "^0 3 " "$T/log/crontab" || fail "--if-missing changed cron: $out"
NO_SYSTEMD=1 sched off >/dev/null
grep -q ai-standards-update "$T/log/crontab" && fail "off kept the cron line"
pass "sem systemd: cron, --if-missing e off"

# ── 3. launchd ───────────────────────────────────────────────────────────────
fresh
out=$(OSN=Darwin sched daily) || fail "launchd: $out"
P="$T/home/Library/LaunchAgents/com.tester.ai-standards-update.plist"
[ -f "$P" ] && grep -q "load $P" "$T/log/launchctl" || fail "plist not loaded: $out"
: >"$T/log/launchctl"
out=$(OSN=Darwin sched --if-missing daily)
grep -q "already scheduled" <<<"$out" && [ ! -s "$T/log/launchctl" ] || fail "--if-missing reloaded launchd: $out"
pass "macOS: launchd; --if-missing não recarrega o job"

# ── 4. update.sh ─────────────────────────────────────────────────────────────
A="$T/ais"; mkdir -p "$A/bin" "$T/home2/.local/bin"
cp "$AIS_HOME/bin/update.sh" "$A/bin/"
printf '#!/bin/sh\necho synced >>"%s"\n' "$T/log/sync" >"$A/bin/sync-agents.sh"; chmod 755 "$A/bin/sync-agents.sh"
upd() { env HOME="$T/home2" PATH="/usr/bin:/bin" AI_STANDARDS_HOME="$A" bash "$A/bin/update.sh" 2>&1; }
out=$(upd) || fail "update without git/ai-auth: $out"
grep -q "nothing to update from" <<<"$out" && grep -q synced "$T/log/sync" || fail "no-source path: $out"
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$T/log/ai-auth" >"$T/home2/.local/bin/ai-auth"; chmod 755 "$T/home2/.local/bin/ai-auth"
out=$(upd) || fail "update via relay: $out"
[ "$(cat "$T/log/ai-auth")" = "setup --update" ] || fail "ai-auth not called as setup --update: $out"
# a bundle inside some other work tree (a git-tracked HOME) is still a bundle
git -C "$T" init -q
: >"$T/log/ai-auth"
out=$(upd)
[ "$(cat "$T/log/ai-auth")" = "setup --update" ] || fail "bundle inside a parent work tree pulled the parent: $out"
rm -rf "$T/.git"; git -C "$A" init -q
: >"$T/log/ai-auth"
out=$(upd)
grep -q "git pull" <<<"$out" && [ ! -s "$T/log/ai-auth" ] || fail "git clone did not pull: $out"
pass "update.sh: clone → git pull; pacote → ai-auth setup --update; sync-agents sempre"

# ── 5. provision-remote.sh (relay) ───────────────────────────────────────────
R="$T/remote"; mkdir -p "$R/.config/ai-standards/bin" "$T/rbin"
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$T/log/remote-sched" >"$R/.config/ai-standards/bin/install-schedule.sh"
cat >"$T/rbin/ssh" <<EOF
#!/bin/bash
echo "\$*" >>"$T/log/ssh-argv"
shift
exec env HOME="$R" PATH="$T/rbin:/usr/bin:/bin" "\$@"
EOF
cat >"$T/rbin/curl" <<EOF
#!/bin/bash
# fake relay: -K <file> gives the login, -o the target, last arg the URL
while [ \$# -gt 0 ]; do case "\$1" in -K) cfg=\$(cat "\$2"); shift ;; -o) o=\$2; shift ;; *) url=\$1 ;; esac; shift; done
[ "\$cfg" = 'user = "relayuser:s3cr3t"' ] || { echo "bad login: \$cfg" >&2; exit 22; }
case "\$url" in */cli.sh) cat >"\$o" <<'CLI'
#!/bin/bash
[ "\$1" = install ] || exit 2
mkdir -p "\$HOME/.local/bin"
printf '#!/bin/sh\\necho "\$AI_AUTH_RELAY \$*" >>"$T/log/remote-ai-auth"\\necho "✅ setup concluído"\\n' >"\$HOME/.local/bin/ai-auth"
chmod 755 "\$HOME/.local/bin/ai-auth"; echo "✅ ai-auth instalado"
CLI
;; *) exit 22 ;; esac
EOF
chmod 755 "$T/rbin/ssh" "$T/rbin/curl"
L="$T/login"; printf '# relay=https://relay.example\nuser = "relayuser:s3cr3t"\n' >"$L"; chmod 600 "$L"
out=$(env HOME="$T/home" PATH="$T/rbin:/usr/bin:/bin" AI_AUTH_LOGIN_FILE="$L" bash "$AIS_HOME/bin/provision-remote.sh" box 6h 2>&1) \
  || fail "provision: $out"
cmp -s "$L" "$R/.config/ai-auth/relay-login" || fail "login not copied: $(cat "$R/.config/ai-auth/relay-login" 2>&1)"
st=$(stat -c %a "$R/.config/ai-auth/relay-login" 2>/dev/null || stat -f %Lp "$R/.config/ai-auth/relay-login")
[ "$st" = 600 ] || fail "remote login mode $st"
grep -q s3cr3t "$T/log/ssh-argv" && fail "login leaked into ssh argv"
[ "$(cat "$T/log/remote-ai-auth")" = "https://relay.example setup --yes" ] || fail "remote setup: $(cat "$T/log/remote-ai-auth" 2>&1) / $out"
[ "$(cat "$T/log/remote-sched")" = 6h ] || fail "remote schedule: $out"
pass "provision-remote: login 0600 pelo stdin (fora do argv), install + setup --yes + agendamento"
rm "$L"
out=$(env HOME="$T/home" PATH="$T/rbin:/usr/bin:/bin" AI_AUTH_LOGIN_FILE="$L" bash "$AIS_HOME/bin/provision-remote.sh" box 2>&1) \
  && fail "provision without a saved login succeeded"
grep -q -- "--gitops" <<<"$out" || fail "no hint without a login: $out"
pass "provision-remote sem login salvo: para e aponta o --gitops"

# ── 6. sync-agentic-stack step 1: relay bundles vs clone ─────────────────────
R2="$T/remote2"; SB="$T/sbin"; mkdir -p "$R2/.config/ai-standards" "$R2/.local/bin" "$SB"
cat >"$SB/ssh" <<EOF
#!/bin/bash
# fake remote: drop the options and host, run the command with the remote HOME
while [[ "\$1" == -* ]]; do shift; done; shift
HOME="$R2" bash -c "\$*" </dev/null
EOF
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$T/log/rsync" >"$SB/rsync"
printf '#!/bin/sh\necho "$*" >>"%s"\n' "$T/log/r2-ai-auth" >"$R2/.local/bin/ai-auth"
chmod 755 "$SB/ssh" "$SB/rsync" "$R2/.local/bin/ai-auth"
stack() { env HOME="$T/home" PATH="$SB:/usr/bin:/bin" REMOTE_USER=u REMOTE_HOME="$R2" \
  bash "$AIS_HOME/scripts/sync-agentic-stack.sh" --host box --only 1 2>&1; }
out=$(stack) || fail "stack step 1 (bundles): $out"
[ "$(cat "$T/log/r2-ai-auth")" = "setup --update --only bundles,bootstrap" ] || fail "bundle remote not updated via relay: $out"
[ ! -e "$T/log/rsync" ] || fail "rsync ran over relay bundles: $(cat "$T/log/rsync")"
mkdir "$R2/.config/ai-standards/.git"; : >"$T/log/r2-ai-auth"
out=$(stack) || fail "stack step 1 (clone): $out"
grep -q ai-standards "$T/log/rsync" && [ ! -s "$T/log/r2-ai-auth" ] || fail "clone remote did not rsync: $out"
pass "sync-agentic-stack: remoto com pacotes do relay → ai-auth setup --update; clone → rsync"

echo "✅ test-update-schedule: ok"
