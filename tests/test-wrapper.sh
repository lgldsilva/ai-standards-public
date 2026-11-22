#!/usr/bin/env bash
# test-wrapper.sh — bin/ai-standards entry point: version/help, dispatch to
# bin/<command>.sh, unknown-command exit code. Pure: no network, no agent
# homes touched; new-worktree/update dispatch verified via a stub AIS_HOME.
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
W="$AIS/bin/ai-standards"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
pass() { echo "  ✓ $1"; }
fail() { echo "  ✗ FALHOU: $1"; RC=1; }
RC=0

# version / help read VERSION next to the repo
v="$("$W" version)"
[ "$v" = "ai-standards $(cat "$AIS/VERSION")" ] && pass "version matches VERSION file" || fail "version mismatch: $v"
"$W" help | grep -q "new-worktree" && pass "help lists commands" || fail "help incomplete"
"$W" --version | grep -q "$(cat "$AIS/VERSION")" && pass "--version alias" || fail "--version broken"

# unknown command → exit 2 with usage
out="$("$W" no-such-cmd 2>&1)"; rc=$?
[ "$rc" = 2 ] && pass "unknown command exits 2" || fail "unknown cmd rc=$rc"
echo "$out" | grep -q "unknown command" && pass "unknown command names the culprit" || fail "no culprit line"

# dispatch: new-worktree/update route to bin/<cmd>.sh — stub them and check exec
mkdir -p "$T/bin"
printf '#!/usr/bin/env bash\necho "stub-new-worktree $*"\n' > "$T/bin/new-worktree.sh"; chmod +x "$T/bin/new-worktree.sh"
printf '#!/usr/bin/env bash\necho "stub-update $*"\n' > "$T/bin/update.sh"; chmod +x "$T/bin/update.sh"
out="$(AI_STANDARDS_HOME="$T" bash "$AIS/bin/ai-standards" new-worktree foo 2>&1)"
[ "$out" = "stub-new-worktree foo" ] && pass "new-worktree dispatch passes args" || fail "dispatch nw: $out"
out="$(AI_STANDARDS_HOME="$T" bash "$AIS/bin/ai-standards" update 2>&1)"
[ "$out" = "stub-update " ] && pass "update dispatch" || fail "dispatch update: $out"

# passthrough: any bin/<x>.sh runs
out="$(AI_STANDARDS_HOME="$T" bash "$AIS/bin/ai-standards" update 2>&1)" # already covered
mkdir -p "$T/bin"; printf '#!/usr/bin/env bash\necho "passthrough $*"\n' > "$T/bin/sync-agents.sh"; chmod +x "$T/bin/sync-agents.sh"
out="$(AI_STANDARDS_HOME="$T" bash "$AIS/bin/ai-standards" sync-agents --check 2>&1)"
[ "$out" = "passthrough --check" ] && pass "passthrough runs bin/<x>.sh with args" || fail "passthrough: $out"

# missing script → clean error
out="$(AI_STANDARDS_HOME="$T" bash "$AIS/bin/ai-standards" doctor 2>&1)"; rc=$?
[ "$rc" = 2 ] && pass "missing script exits 2" || fail "missing script rc=$rc"

[ "$RC" = 0 ] && echo "✅ test-wrapper: ok" || exit 1
