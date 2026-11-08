#!/usr/bin/env bash
# test-bootstrap.sh — bin/bootstrap.sh on a fresh machine:
#   1. with git: global core.hooksPath + init.defaultBranch, then agents synced;
#   2. without git (a relay-bundle install on a bare image): the git step is
#      skipped with a note and the rest still runs — agents synced, rc 0.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }
pass() { echo "  ✓ $1"; }

T="$(mktemp -d "${TMPDIR:-/tmp}/ais-boot.XXXXXX")"
trap 'rm -rf "$T"' EXIT

# A copy of bootstrap.sh with its collaborators stubbed (they log their call).
A="$T/ais"; mkdir -p "$A/bin" "$A/git-hooks" "$T/log"
cp "$AIS_HOME/bin/bootstrap.sh" "$A/bin/"
for s in sync-agents.sh doctor.sh network-profile.sh install-schedule.sh; do
  printf '#!/bin/bash\necho "%s $*" >>"%s/log/calls"\n' "$s" "$T" >"$A/bin/$s"; chmod 755 "$A/bin/$s"
done

# PATH with the system tools except git (macOS has a /usr/bin/git shim).
NOGIT="$T/nogit"; mkdir -p "$NOGIT"
for d in /bin /usr/bin; do
  for f in "$d"/*; do
    n=$(basename "$f"); case "$n" in git|git-*) continue ;; esac
    [ -e "$NOGIT/$n" ] || ln -s "$f" "$NOGIT/$n"
  done
done
FB="$T/fakebin"; mkdir -p "$FB"
printf '#!/bin/bash\necho "git $*" >>"%s/log/calls"\n' "$T" >"$FB/git"; chmod 755 "$FB/git"

boot() { # $1=PATH
  rm -f "$T/log/calls"
  env -u XDG_CONFIG_HOME HOME="$T/home" PATH="$1" AIS_NO_SCHEDULE=1 AI_STANDARDS_HOME="$A" \
    bash "$A/bin/bootstrap.sh" </dev/null 2>&1
}

# ── 1. with git ─────────────────────────────────────────────────────────────
out=$(boot "$FB:$NOGIT") || fail "with git: $out"
grep -qx "git config --global core.hooksPath $A/git-hooks" "$T/log/calls" || fail "hooksPath not set: $(cat "$T/log/calls")"
grep -qx "git config --global init.defaultBranch main" "$T/log/calls" || fail "defaultBranch not set"
grep -q '^sync-agents.sh' "$T/log/calls" || fail "agents not synced"
pass "with git: global hooks configured, agents synced"

# ── 2. without git ──────────────────────────────────────────────────────────
[ ! -e "$NOGIT/git" ] || fail "git still reachable"
out=$(boot "$NOGIT") || fail "without git: rc!=0: $out"
grep -q 'git not found' <<<"$out" || fail "no note about the skipped git step: $out"
grep -q '^sync-agents.sh' "$T/log/calls" || fail "agents not synced without git"
grep -q '^doctor.sh' "$T/log/calls" || fail "doctor not run without git"
pass "without git: hooks step skipped with a note, the rest ran (rc 0)"

echo "✅ test-bootstrap OK"
