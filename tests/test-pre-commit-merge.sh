#!/usr/bin/env bash
# test-pre-commit-merge.sh — pull-before-commit check vs. merge commits.
# Covers:
#  (a) merge of origin/main in progress → allowed
#  (b) stale branch, no merge → still blocked
#  (c) merge of another branch while still behind origin/main → still blocked
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
export AI_STANDARDS_HOME="$T/ais-home"
mkdir -p "$AI_STANDARDS_HOME"; : > "$AI_STANDARDS_HOME/standards.env"

pass=0; fail=0
check() { # description  expected_exit  actual_exit
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected exit $2, got $3)"; fail=$((fail+1)); fi
}

# Bare origin with main seeded without hooks (empty hooksPath overrides any
# host global core.hooksPath, which would block commits to main).
mkdir -p "$T/nohooks"
git init -q --bare -b main "$T/origin.git"
git init -q -b main "$T/seed"
( cd "$T/seed" && git config core.hooksPath "$T/nohooks" \
  && git config user.name t && git config user.email t@t \
  && echo base > base && git add base && git commit -q -m "chore: base" \
  && git push -q "$T/origin.git" main )

git clone -q "$T/origin.git" "$T/work"
cd "$T/work" || exit 1
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t

git switch -q -c feature/a
echo a > a; git add a
git commit -q -m "feat(a): add a" >/dev/null 2>&1; check "fresh feature commit passes" 0 $?
git switch -q -c feature/other main
echo o > o; git add o
git commit -q -m "feat(o): add o" >/dev/null 2>&1; check "fresh other-branch commit passes" 0 $?
git switch -q feature/a

# Advance origin/main behind our back.
( cd "$T/seed" && echo up > up && git add up && git commit -q -m "chore: upstream" \
  && git push -q "$T/origin.git" main )
git fetch -q origin

# (b) stale branch, no merge → blocked
echo a2 >> a; git add a
git commit -q -m "feat(a): more a" >/dev/null 2>&1; check "(b) stale branch without merge blocked" 1 $?
git reset -q --hard

# (c) merge of another branch while still behind origin/main → blocked
git merge -q --no-ff --no-commit feature/other >/dev/null 2>&1
git rev-parse -q --verify MERGE_HEAD >/dev/null; check "(c) setup: merge in progress" 0 $?
git commit -q -m "chore: merge other" >/dev/null 2>&1; check "(c) merge of other branch while behind blocked" 1 $?
git merge --abort

# (a) merge of origin/main in progress → allowed
git merge -q --no-ff --no-commit origin/main >/dev/null 2>&1
git rev-parse -q --verify MERGE_HEAD >/dev/null; check "(a) setup: merge in progress" 0 $?
git commit -q -m "chore: merge origin/main" >/dev/null 2>&1; check "(a) merge of origin/main allowed" 0 $?
[ "$(git rev-list --count HEAD..origin/main)" -eq 0 ]; check "(a) branch now contains origin/main" 0 $?

echo "  pre-commit-merge: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
