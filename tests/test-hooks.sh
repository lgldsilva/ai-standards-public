#!/usr/bin/env bash
# test-hooks.sh — regression test for git hooks.
# Covers:
#  (1) ais_load_env under set -e does not abort the hook
#  (2) Conventional Commits / main blocked
#  (3) AI_STANDARDS_SKIP alone does NOT bypass (needs ALLOW + REASON)
#  (4) full authorized skip works
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
git init -q -b main
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t

pass=0; fail=0
check() { # description  expected_exit  actual_exit
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected exit $2, got $3)"; fail=$((fail+1)); fi
}

# Isolate standards.env from host (user ALLOW_SKIP does not leak into test).
export AI_STANDARDS_HOME="$T/ais-home"
mkdir -p "$AI_STANDARDS_HOME"
# empty standards.env = ALLOW_SKIP disabled
: > "$AI_STANDARDS_HOME/standards.env"

# (1) SKIP alone does NOT create commit on main (no ALLOW)
echo x>x; git add x
AI_STANDARDS_SKIP=1 git commit -q -m "chore: init" >/dev/null 2>&1
check "SKIP alone does NOT bypass (no ALLOW)" 1 $?

# (1b) SKIP + REASON without ALLOW still refuses
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="motivo longo o suficiente" \
  git commit -q -m "chore: init" >/dev/null 2>&1
check "SKIP+REASON without ALLOW still refuses" 1 $?

# (1c) ALLOW + SKIP without REASON refuses
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
AI_STANDARDS_SKIP=1 git commit -q -m "chore: init" >/dev/null 2>&1
check "ALLOW+SKIP without REASON refuses" 1 $?

# (1d) ALLOW + SKIP + REASON authorizes (base on main)
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: criar base isolada" \
  git commit -q -m "chore: init" >/dev/null 2>&1
check "ALLOW+SKIP+REASON authorizes base on main" 0 $?
git rev-parse --verify -q main >/dev/null 2>&1; check "main exists after base" 0 $?

# Disable ALLOW again for the rest of the blocking tests
: > "$AI_STANDARDS_HOME/standards.env"

# (2) feature + valid Conventional Commit passes
git switch -q -c feature/t; echo a>a; git add a
git commit -q -m "feat(x): add a" >/dev/null 2>&1; check "valid commit on feature passes" 0 $?

# (3) non-conventional message is blocked
echo a2>>a; git add a
git commit -q -m "mensagem ruim" >/dev/null 2>&1; check "non-conventional msg blocked" 1 $?

# (4) direct commit on main is blocked
git stash -q -u 2>/dev/null; git switch -q main; echo b>b; git add b
git commit -q -m "feat(y): b" >/dev/null 2>&1; check "direct commit on main blocked" 1 $?

echo "  --- $pass passed, $fail failed ---"
[ "$fail" -eq 0 ]
