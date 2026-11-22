#!/usr/bin/env bash
# test-sync-only.sh — AIS_SYNC_ONLY subset selection: excluded harnesses get an
# explicit skip line, listed harnesses still sync, empty/unset means everyone.
# Pure: runs --check (no writes) against a fake HOME; no network, no agent homes.
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-only.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude" "$FAKE/.codex" "$FAKE/.grok"
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ FALHOU: $1"; exit 1; }

run_check() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS" AIS_SYNC_PLUGINS=0 AIS_SYNC_ONLY="${1:-}" \
  bash "$AIS/bin/sync-agents.sh" --check 2>&1; }

# 1. unset → no exclusion lines
out="$(run_check '')"
echo "$out" | grep -q "excluded by AIS_SYNC_ONLY" && fail "unset still excluded something" || pass "unset: no exclusions"

# 2. subset → excluded harnesses named, listed harness not excluded
out="$(run_check 'codex')"
echo "$out" | grep -q "claude excluded by AIS_SYNC_ONLY" || fail "claude not excluded when listing codex"
echo "$out" | grep -q "grok excluded by AIS_SYNC_ONLY" || fail "grok not excluded when listing codex"
echo "$out" | grep -q "codex excluded by AIS_SYNC_ONLY" && fail "codex excluded despite being listed" || pass "subset: only listed harnesses remain"

# 3. unknown label is harmless (no crash, still excluded everything else)
out="$(run_check 'nonexistent')" ; rc=$?
[ "$rc" = 0 ] || [ "$rc" = 1 ] || fail "unknown label crashed (rc=$rc)"
echo "$out" | grep -q "codex excluded" || fail "unknown label lost codex exclusion"
pass "unknown label: tolerated, others still excluded"

echo "✅ test-sync-only: ok"
