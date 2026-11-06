#!/usr/bin/env bash
# test-hooks.sh — regression test for git hooks.
# Covers:
#  (1) ais_load_env under set -e does not abort the hook
#  (2) Conventional Commits / main blocked
#  (3) AI_STANDARDS_SKIP alone does NOT bypass (needs ALLOW + REASON)
#  (4) full authorized skip works
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Host git config must not leak in: a global commit.gpgsign=true makes every
# test commit depend on a reachable gpg-agent (fails in sandboxes/CI).
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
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

# (5) COVER_PKGS: coverage floor applies only to gate packages
# Mini Go module: pkg/gate is fully tested; pkg/io has no tests (would drag avg down).
G="$T/gorepo"
mkdir -p "$G/pkg/gate" "$G/pkg/io"
cd "$G" || exit 1
git init -q -b main
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t
cat > go.mod <<'EOF'
module example.com/gorepo

go 1.22
EOF
cat > pkg/gate/gate.go <<'EOF'
package gate

func Add(a, b int) int { return a + b }
EOF
cat > pkg/gate/gate_test.go <<'EOF'
package gate

import "testing"

func TestAdd(t *testing.T) {
	if Add(1, 2) != 3 {
		t.Fatal("Add")
	}
}
EOF
cat > pkg/io/io.go <<'EOF'
package io

// Untested shell-out style code — must not fail coverage when COVER_PKGS is set.
func ShellOut() string { return "live-io" }
EOF
printf '%s\n' 'COVER_PKGS="./pkg/gate/..."' 'COVERAGE_MIN=90' > .ai-standards.env

# Base commit on main with skip (ALLOW is global-only; re-create home if needed)
mkdir -p "$AI_STANDARDS_HOME"
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: base do modulo go" \
  git add -A && git commit -q -m "chore: go module base" >/dev/null 2>&1
: > "$AI_STANDARDS_HOME/standards.env"

git switch -q -c feature/cover
echo "// touch" >> pkg/gate/gate.go
git add pkg/gate/gate.go
# Simulate pre-push coverage path by invoking the hook script directly would need
# a remote; instead unit-test ais_load_repo_env + ais_go_cover_pkgs + the go test floor.
# shellcheck source=/dev/null
. "$AIS/git-hooks/_lib.sh"
ais_load_repo_env "$G"
got_pkgs="$(ais_go_cover_pkgs)"
if [ "$got_pkgs" = "./pkg/gate/..." ]; then
  check "ais_go_cover_pkgs reads .ai-standards.env" 0 0
else
  check "ais_go_cover_pkgs reads .ai-standards.env" 0 1
  echo "    got: $got_pkgs" >&2
fi

# Coverage floor on gate only must be ≥ 90%
go test -count=1 -coverprofile=$T/ais_cover_test.out ./pkg/gate/... >/dev/null 2>&1
pct="$(go tool cover -func=$T/ais_cover_test.out | awk '/^total:/ {gsub("%","",$3); print $3}')"
if awk -v p="${pct:-0}" 'BEGIN{exit (p+0 < 90)}'; then
  check "COVER_PKGS gate package ≥90% (got ${pct}%)" 0 0
else
  check "COVER_PKGS gate package ≥90% (got ${pct}%)" 0 1
fi

# Whole-module coverage must be BELOW 90% (proves why COVER_PKGS is needed)
go test -count=1 -coverprofile=$T/ais_cover_all.out ./... >/dev/null 2>&1
pct_all="$(go tool cover -func=$T/ais_cover_all.out | awk '/^total:/ {gsub("%","",$3); print $3}')"
if awk -v p="${pct_all:-100}" 'BEGIN{exit (p+0 >= 90)}'; then
  check "whole-module coverage <90% without COVER_PKGS (got ${pct_all}%)" 0 0
else
  check "whole-module coverage <90% without COVER_PKGS (got ${pct_all}%)" 0 1
fi

# Repo must not authorize ALLOW_SKIP via .ai-standards.env
mkdir -p "$AI_STANDARDS_HOME"
: > "$AI_STANDARDS_HOME/standards.env"
unset AI_STANDARDS_ALLOW_SKIP
printf '%s\n' 'COVER_PKGS="./pkg/gate/..."' 'AI_STANDARDS_ALLOW_SKIP=1' > .ai-standards.env
ais_load_repo_env "$G"
if [ "${AI_STANDARDS_ALLOW_SKIP:-}" = "1" ]; then
  check "repo .ai-standards.env cannot set ALLOW_SKIP" 0 1
else
  check "repo .ai-standards.env cannot set ALLOW_SKIP" 0 0
fi

# (6) Fast lint in pre-commit (core/60 §"Where the gates run": pre-commit = ✅).
#     Block on staged violations; WARN+proceed when a tool is absent.
: > "$AI_STANDARDS_HOME/standards.env"   # ALLOW_SKIP off so the lint gate runs

# (6a) staged unformatted Go → commit BLOCKED (gofmt)
L="$T/lint"; mkdir -p "$L"; cd "$L" || exit 1
git init -q -b main; git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
printf 'module example.com/lint\n\ngo 1.22\n' > go.mod
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="autorizado: base do repo de lint" \
  git add -A && git commit -q -m "chore: base" >/dev/null 2>&1
: > "$AI_STANDARDS_HOME/standards.env"
git switch -q -c feature/lint
printf 'package main\nfunc main(){v:=1;_=v}\n' > main.go   # badly formatted
git add main.go
git commit -q -m "feat: bad fmt" >/dev/null 2>&1
check "staged unformatted Go blocked by gofmt" 1 $?

# (6b) formatted Go → commit proceeds
gofmt -w main.go; git add main.go
git commit -q -m "feat: good fmt" >/dev/null 2>&1
check "formatted Go commits OK" 0 $?

# (6c) staged secret → commit BLOCKED (gitleaks), when the tool is present
if command -v gitleaks >/dev/null 2>&1 && gitleaks protect --help >/dev/null 2>&1; then
  # composed at runtime so this file itself is not a gitleaks finding
  printf 'SLACK_TOKEN=%s-%s-%s\n' xoxb 123456789012 098765432109 > config.env
  git add config.env
  git commit -q -m "feat: leak" >/dev/null 2>&1
  check "staged secret blocked by gitleaks" 1 $?
else
  echo "  · gitleaks absent — skipping staged-secret case"
fi

# (6d) Python repo, no linter installed → commit proceeds (degrade to warn)
P="$T/pydegrade"; mkdir -p "$P"; cd "$P" || exit 1
git init -q -b main; git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="autorizado: base python" \
  git add -A 2>/dev/null; git commit -q -m "chore: base" >/dev/null 2>&1
: > "$AI_STANDARDS_HOME/standards.env"
git switch -q -c feature/py
printf 'x = 1\n' > app.py   # ruff/flake8-clean; linter absent here → warn+proceed
git add app.py
git commit -q -m "feat: py" >/dev/null 2>&1
check "Python without linter degrades to warning" 0 $?

cd "$T" || exit 1

# (7) Go static checks (ais_go_static_checks): go vet BLOCKS on findings;
#     govulncheck is non-blocking (warns; absent → warns). Sources _lib.sh directly
#     (like §5) so the coverage/push machinery does not interfere.
V="$T/vetbug"; mkdir -p "$V/vetbug"; cd "$V" || exit 1
cat > go.mod <<'EOF'
module example.com/vetbug

go 1.22
EOF
cat > vetbug/b.go <<'EOF'
package vetbug

import "fmt"

func B() {
	fmt.Printf("%d") // vet: Printf format %d reads arg #1, but call has 0 args
}
EOF
# shellcheck source=/dev/null
. "$AIS/git-hooks/_lib.sh"
ais_go_static_checks >$T/ais_vet_test.log 2>&1; vrc=$?
if [ "$vrc" -ne 0 ]; then
  check "ais_go_static_checks blocks on go vet finding" 0 0
else
  check "ais_go_static_checks blocks on go vet finding" 0 1; sed 's/^/    /' $T/ais_vet_test.log >&2
fi

C="$T/vetclean"; mkdir -p "$C/clean"; cd "$C" || exit 1
cat > go.mod <<'EOF'
module example.com/vetclean

go 1.22
EOF
cat > clean/c.go <<'EOF'
package clean

func C() int { return 1 }
EOF
ais_go_static_checks >$T/ais_vetclean.log 2>&1; crc=$?
if [ "$crc" -eq 0 ]; then
  check "ais_go_static_checks clean module proceeds (govulncheck absent warns)" 0 0
else
  check "ais_go_static_checks clean module proceeds (govulncheck absent warns)" 0 1; sed 's/^/    /' $T/ais_vetclean.log >&2
fi

cd "$T" || exit 1

# ---- Temp isolation: no fixed /tmp path may survive in the hooks ----------
# A fixed path (e.g. /tmp/ais_cover.out) is clobbered when two repos run their
# hooks concurrently — a foreign coverage profile makes `go tool cover` abort
# with "cannot run go list".
if grep -rn '/tmp/ais_' "$AIS/git-hooks/" >/dev/null 2>&1; then
  check "hooks use no fixed /tmp/ais_* path" 0 1
  grep -rn '/tmp/ais_' "$AIS/git-hooks/" | sed 's/^/    /' >&2
else
  check "hooks use no fixed /tmp/ais_* path" 0 0
fi

# Two independent hook runs must not share a scratch directory...
# shellcheck disable=SC2016  # $1 must expand in the child shell, not here
probe='. "$1/git-hooks/_lib.sh"; ais_tmp cover.out'
d1="$(env -u AIS_TMPDIR bash -c "$probe" _ "$AIS")"
d2="$(env -u AIS_TMPDIR bash -c "$probe" _ "$AIS")"
rc=0; [ "$d1" != "$d2" ] || rc=1
check "ais_tmp gives each run its own directory" 0 "$rc"

# ...the path must survive a command substitution (subshell) inside the run...
# shellcheck disable=SC2016  # same: expansion belongs to the child shell
write_probe='. "$1/git-hooks/_lib.sh"; echo hello >"$(ais_tmp probe.log)"; cat "$(ais_tmp probe.log)"'
written="$(env -u AIS_TMPDIR bash -c "$write_probe" _ "$AIS")"
rc=0; [ "$written" = "hello" ] || rc=1
check "ais_tmp path is writable across subshells" 0 "$rc"

# ...and be removed when the run ends.
rc=0; [ ! -e "$d1" ] || rc=1
check "ais_tmp directory is cleaned up on exit" 0 "$rc"

# ---- Deletion-only push skips the gates ----------------------------------
# Deleting a merged branch pushes no objects, so running the suite there only
# tests whatever the worktree happens to hold — and blocked a real branch
# delete for minutes. The repo below has a FAILING test on purpose: the push of
# the branch must be refused, the delete of the same branch must go through.
D="$T/delrepo"; R="$T/delremote.git"
git init -q --bare "$R"
mkdir -p "$D"; cd "$D" || exit 1
git init -q -b main
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t
git remote add origin "$R"
cat > test_fails.py <<'PYEOF'
def test_fails():
    assert False
PYEOF
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
git add -A
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: base do repo de delete" \
  git commit -q -m "chore: base" >/dev/null 2>&1
git switch -q -c feature/doomed
echo "# touch" >> test_fails.py
git add -A
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: commit no repo de delete" \
  git commit -q -m "chore: doomed" >/dev/null 2>&1

# Gates DO run on a normal push: the failing test blocks it.
: > "$AI_STANDARDS_HOME/standards.env"
git push -q origin feature/doomed >/dev/null 2>&1
check "failing test blocks a normal push" 1 $?

# Land the branch on the remote with an authorized skip, so there is something
# to delete without the gate having to pass.
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: semear branch remota" \
  git push -q origin feature/doomed >/dev/null 2>&1
check "branch seeded on the test remote" 0 $?
: > "$AI_STANDARDS_HOME/standards.env"

# The delete itself must pass with the gates untouched (no skip variables).
del_out="$(git push origin --delete feature/doomed 2>&1)"; del_rc=$?
check "deletion-only push is allowed with failing tests" 0 "$del_rc"
case "$del_out" in
  *"deletion-only push"*) check "deletion-only push is reported as skipped" 0 0 ;;
  *) check "deletion-only push is reported as skipped" 0 1; printf '    %s\n' "$del_out" >&2 ;;
esac
case "$del_out" in
  *"stack: Python"*) check "deletion-only push does not run the suite" 0 1 ;;
  *) check "deletion-only push does not run the suite" 0 0 ;;
esac

# Deleting main is still a push to main: stays blocked.
git push -q origin --delete main >/dev/null 2>&1
check "deleting main is still blocked" 1 $?

cd "$T" || exit 1

echo "  --- $pass passed, $fail failed ---"
[ "$fail" -eq 0 ]
