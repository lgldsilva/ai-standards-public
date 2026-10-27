#!/usr/bin/env bash
# test-pre-commit-repo-base.sh — per-repo AI_STANDARDS_BASE_BRANCH in pre-commit.
# Origin has an unrelated-history 'main' plus the real default 'master'.
#  (a) without repo override → blocked (global base is 'main')
#  (b) with committed .ai-standards.env base=master → allowed
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
export AI_STANDARDS_HOME="$T/ais-home"
mkdir -p "$AI_STANDARDS_HOME"; printf 'AI_STANDARDS_BASE_BRANCH="main"\n' > "$AI_STANDARDS_HOME/standards.env"

pass=0; fail=0
check() { # description  expected_exit  actual_exit
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected exit $2, got $3)"; fail=$((fail+1)); fi
}

mkdir -p "$T/nohooks"
git init -q --bare -b master "$T/origin.git"
git init -q -b master "$T/seed"
( cd "$T/seed" && git config core.hooksPath "$T/nohooks" && git config user.name t && git config user.email t@t \
  && echo base > base && git add base && git commit -q -m "chore: base" && git push -q "$T/origin.git" master \
  && git switch -q --orphan main && echo other > other && git add other && git commit -q -m "chore: unrelated" \
  && git push -q "$T/origin.git" main )

git clone -q -b master "$T/origin.git" "$T/work"
cd "$T/work" || exit 1
git config core.hooksPath "$AIS/git-hooks"; git config user.name t; git config user.email t@t
git switch -q -c feature/a
echo a > a; git add a
git commit -q -m "feat(a): add a" >/dev/null 2>&1; check "(a) unrelated origin/main blocks without repo override" 1 $?

printf 'AI_STANDARDS_BASE_BRANCH="master"\n' > .ai-standards.env; git add .ai-standards.env
git commit -q -m "chore: set base branch" >/dev/null 2>&1; check "(b) repo override base=master allows commit" 0 $?

echo "  pre-commit-repo-base: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
