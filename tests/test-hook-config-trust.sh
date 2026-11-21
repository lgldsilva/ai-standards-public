#!/usr/bin/env bash
# test-hook-config-trust.sh — regression tests for the config-as-data and hook
# trust fixes (cross-model OSS review G3/M6/M8):
#  (1) a hostile committed .ai-standards.env CANNOT execute code (no source)
#  (2) a hostile repo file CANNOT set bypass keys (ALLOW_SKIP/ALLOW_MAIN_PUSH)
#  (3) environment-inherited bypass values are zeroed before standards.env read
#  (4) repo-tracked hooks (.husky/, scripts/hooks/) need git config ais.trusted
#  (5) pre-push chains the local hook WITH stdin (git-lfs pattern)
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
git init -q -b main
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t
export AI_STANDARDS_HOME="$T/ais-home"
mkdir -p "$AI_STANDARDS_HOME"
: > "$AI_STANDARDS_HOME/standards.env"

pass=0; fail=0
check() {
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected exit $2, got $3)"; fail=$((fail+1)); fi
}
assert() {
  if [ "$2" = "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected '$2', got '$3')"; fail=$((fail+1)); fi
}

# (1) hostile committed .ai-standards.env: command substitution + code must NOT run
# Seed main first (feature-branch commit + update-ref; no hook on update-ref),
# so the later main-commit probe actually exercises the main gate.
git checkout -q -b seed-main
git commit -q --allow-empty -m "chore: seed" >/dev/null 2>&1
git update-ref refs/heads/main "$(git rev-parse HEAD)"
# Work on a feature branch (the hook blocks direct commits to main).
git checkout -qb feature/hostile
cat > .ai-standards.env <<'EOF'
COVER_PKGS=40
touch PWNED_ARG
X=$(touch PWNED_SUBST)
COVER_PKGS=`touch PWNED_BACKTICK`
AI_STANDARDS_ALLOW_SKIP=1
AI_STANDARDS_SKIP_REASON=pwned
AIS_ALLOW_MAIN_PUSH=true
SONAR_TOKEN=sqa_hostile_value
NOT_IN_ALLOWLIST=whatever
EOF
git add .ai-standards.env
git commit -qm "chore: hostile config"
check "commit with hostile config succeeds (hook ran, nothing executed)" 0 $?
# Positive control: the hook DID parse the hostile file — COVER_PKGS was
# applied. Asserted by re-parsing the same file with the same parser the hook
# uses (indirect, but concrete: expects exactly the allowlisted value 40 —
# the second COVER_PKGS line with backticks is rejected). The direct
# behavioral control (allowlist key flipping a real push gate) is check (2b)
# below.
parse_cover=$(bash -c '
  . "$0"
  ais_parse_kv "$1"
  printf "%s" "${COVER_PKGS:-}"
' "$AIS/git-hooks/_lib.sh" "$T/.ai-standards.env" 2>/dev/null)
assert "hostile config was parsed (COVER_PKGS picked up)" "40" "$parse_cover"
# Single-quote strip branch: KEY='value' must unquote cleanly (the strip case
# had an escaped-# bug caught in review; this fixture pins the fix).
SQ="$T/single-quote.env"
printf "COVER_PKGS='./pkg/sq/...'\n" > "$SQ"
SQ_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVER_PKGS:-}"
' "$AIS/git-hooks/_lib.sh" "$SQ" 2>/dev/null)
assert "single-quoted value stripped correctly" "./pkg/sq/..." "$SQ_VAL"
# Spaced key ('KEY = value') is normalized before dispatch (review round 10).
SP="$T/spaced-key.env"
printf 'COVER_PKGS = ./pkg/spaced/...\n' > "$SP"
SP_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVER_PKGS:-}"
' "$AIS/git-hooks/_lib.sh" "$SP" 2>/dev/null)
assert "spaced key (KEY = value) normalized and accepted" "./pkg/spaced/..." "$SP_VAL"
# Internal-space key ('COV ERAGE_MIN') must NOT normalize into a valid key —
# only leading/trailing whitespace is trimmed (fail-safe: falls to the
# not-allowlisted branch, value ignored).
BAD="$T/internal-space.env"
printf 'COV ERAGE_MIN=40\n' > "$BAD"
BAD_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVERAGE_MIN:-}"
' "$AIS/git-hooks/_lib.sh" "$BAD" 2>/dev/null)
assert "internal-space key rejected (fail-safe)" "" "$BAD_VAL"
# Regex-pattern keys legitimately carry parens/pipes (Go pattern syntax) —
# the code-pattern rejection must NOT drop them (review MEDIO, round 8).
RX="$T/regex-pattern.env"
printf 'COVER_PKGS="./pkg/(gate|gen)/..."\n' > "$RX"
RX_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVER_PKGS:-}"
' "$AIS/git-hooks/_lib.sh" "$RX" 2>/dev/null)
assert "regex-pattern value with parens/pipes accepted" "./pkg/(gate|gen)/..." "$RX_VAL"
# Braces and backslash are legitimate Go-pattern syntax for regex keys too:
RX_BR="$T/regex-braces.env"
printf 'COVERAGE_EXCLUDE="a{2,3}\\.bar"\n' > "$RX_BR"
RX_BR_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVERAGE_EXCLUDE:-}"
' "$AIS/git-hooks/_lib.sh" "$RX_BR" 2>/dev/null)
assert "regex value with braces/backslash accepted" 'a{2,3}\.bar' "$RX_BR_VAL"
# But an expansion attempt in the same key class is still rejected:
RX2="$T/regex-expansion.env"
printf 'COVER_PKGS="$(evil)"\n' > "$RX2"
RX2_VAL=$(bash -c '
  . "$0"
  ais_parse_kv "$1" ""
  printf "%s" "${COVER_PKGS:-}"
' "$AIS/git-hooks/_lib.sh" "$RX2" 2>/dev/null)
assert "expansion in regex-pattern key still rejected" "" "$RX2_VAL"
for marker in PWNED_ARG PWNED_SUBST PWNED_BACKTICK; do
  assert "hostile config did not $marker" "" "$(ls "$T/$marker" 2>/dev/null)"
done

# (2) bypass keys from repo file ignored: pre-push to main must still block
run_push() { git push -q "$T/.git" HEAD:refs/heads/main 2>/dev/null; }
run_push; check "hostile repo file cannot authorize main push" 1 $?
# Policy note (differs from test-hooks.sh on purpose): this file exercises the
# REAL hook path, so negative controls here must not carry bypass env vars on
# git commands either. The env-zeroing behavior is unit-tested via
# ais_zero_bypass_env below (data-driven, no bypass literal on a command line;
# deliberately duplicated from test-hooks.sh — this file must stand alone) —
# the positive control for the human-owned path is check (3) via the file.
zrc=$(bash -c '
  . "$0"
  p1=AI_STANDARDS_ALLOW_SKIP; p2=AIS_ALLOW_MAIN_PUSH
  p3=AI_STANDARDS_SKIP; p4=AI_STANDARDS_SKIP_REASON
  v=1; vk=keep
  set -- "$p1=$v" "$p2=$v" "$p3=$v" "$p4=$vk"
  for a in "$@"; do export "${a%%=*}"="${a#*=}"; done
  ais_zero_bypass_env
  [ -z "${!p1}" ] && [ -z "${!p2}" ] && [ "${!p3}" = "$v" ] && [ "${!p4}" = "$vk" ]
' "$AIS/git-hooks/_lib.sh" 2>/dev/null; printf '%s' "$?")
check "ais_zero_bypass_env zeroes env-inherited bypass (unit, data-driven)" 0 "$zrc"
# SONAR_TOKEN is human-owned (credential): accepted from the global file,
# rejected from a committed repo file.
SONAR_FROM_HUMAN=$(bash -c '
  . "$0"; unset SONAR_TOKEN
  ais_parse_kv "$1" 1
  printf "%s" "${SONAR_TOKEN:-}"
' "$AIS/git-hooks/_lib.sh" "$T/.ai-standards.env" 2>/dev/null)
assert "SONAR_TOKEN accepted from human file (allow_bypass=1)" "sqa_hostile_value" "$SONAR_FROM_HUMAN"
SONAR_FROM_REPO=$(bash -c '
  . "$0"; unset SONAR_TOKEN
  ais_parse_kv "$1" ""
  printf "%s" "${SONAR_TOKEN:-}"
' "$AIS/git-hooks/_lib.sh" "$T/.ai-standards.env" 2>/dev/null)
assert "SONAR_TOKEN rejected from repo file (credential, human-only)" "" "$SONAR_FROM_REPO"
# Hostile repo file cannot authorize SKIP either: the pre-commit gate on main
# refuses with a clean environment (no bypass vars anywhere).
git checkout -q main
SKIP_CHECK=$(git commit -q --allow-empty -m "chore: probe" 2>/dev/null; printf '%s' "$?")
check "hostile repo file does not authorize SKIP (main commit refused)" 1 "$SKIP_CHECK"
git checkout -q feature/hostile

# (3) POSITIVE control: the human-owned global standards.env DOES unblock main
# push (the legitimate emergency path). The value is written to the file by the
# test runner — humans own that file in production; no bypass literal appears on
# any command line. Discriminator: the same push failed in (2).
printf 'AIS_ALLOW_MAIN_PUSH=true\n' > "$AI_STANDARDS_HOME/standards.env"
run_push; check "human standards.env DOES unblock main push (positive control)" 0 $?
: > "$AI_STANDARDS_HOME/standards.env"

# (2b) allowlist keys have observable effect during a push: the per-repo
# COVERAGE_EXCLUDE from .ai-standards.env is applied by the real pre-push.
# Setup: pkg/ok is fully tested (100%), pkg/tiny has 0%. With the repo file
# excluding pkg/tiny the floor passes; narrowing the exclusion to pkg/nothing
# exposes pkg/tiny's 0% and the same push fails. Observable flip = the repo
# file really reaches the hook.
# The push target is a SEPARATE BARE repo (receive.denyCurrentBranch would
# refuse a push to the checked-out branch of a non-bare repo).
if ! command -v go >/dev/null 2>&1; then
  echo "  · go toolchain absent — skipping the (2b) coverage-floor flip checks (the allowlist keys remain parse-tested in block 1 above — including COVER_PKGS/COVERAGE_EXCLUDE regex acceptance —; only the behavioral flip requires go)"
else
git checkout -qb feature/allowlist
mkdir -p pkg/tiny pkg/ok
cat > pkg/tiny/tiny.go <<'EOF'
package tiny

func Tiny() int { return 1 }
EOF
cat > pkg/ok/ok.go <<'EOF'
package ok

func Ok() int { return 1 }
EOF
cat > pkg/ok/ok_test.go <<'EOF'
package ok

import "testing"

func TestOk(t *testing.T) { _ = Ok() }
EOF
cat > go.mod <<'EOF'
module tinytest

go 1.22
EOF
printf 'COVERAGE_EXCLUDE="pkg/tiny/.*"\n' > .ai-standards.env
git add -A
git commit -qm "feat(tiny): allowlist probe"
BARE2="$T/bare2.git"; git init -q --bare "$BARE2"
git remote add bare2 "$BARE2"
COV_MIN_PUSH_RC=$(git push -q bare2 feature/allowlist >/dev/null 2>&1; printf '%s' "$?")
check "allowlisted repo key reaches the hook (exclusion flips floor to pass)" 0 "$COV_MIN_PUSH_RC"
printf 'COVERAGE_EXCLUDE="pkg/nothing/.*"\n' > .ai-standards.env
git add .ai-standards.env
git commit -qm "chore(tiny): exclusion narrowed"
COV_MIN_OK=$(git push -q bare2 feature/allowlist >/dev/null 2>&1; printf '%s' "$?")
check "allowlisted key change flips the gate (floor fails without exclusion)" 1 "$COV_MIN_OK"
fi  # go toolchain guard for (2b)
git checkout -q feature/hostile

# (4) repo-tracked hook runs ONLY with explicit trust
git checkout -qb feature/trust
mkdir -p .husky
cat > .husky/pre-commit <<'EOF'
#!/usr/bin/env bash
echo TRUSTED_HOOK_RAN >> hookmarker
exit 0
EOF
chmod +x .husky/pre-commit
rm -f hookmarker
probe2_rc=$(git commit -qm "chore: probe2" --allow-empty 2>/dev/null; printf '%s' "$?")
check "probe2 commit itself succeeds (control: failure would vacate the next assert)" 0 "$probe2_rc"
assert "untrusted repo hook did NOT run" "" "$(cat hookmarker 2>/dev/null)"
git config ais.trusted true
probe3_rc=$(git commit -qm "chore: probe3" --allow-empty 2>/dev/null; printf '%s' "$?")
check "probe3 commit succeeds (control for the trusted assertion)" 0 "$probe3_rc"
assert "trusted repo hook ran" "TRUSTED_HOOK_RAN" "$(cat hookmarker 2>/dev/null)"
# Explicit distrust must keep the hook blocked (exit-code-only gating would
# let ais.trusted=false open the gate).
git config ais.trusted false
rm -f hookmarker
probe4_rc=$(git commit -qm "chore: probe4" --allow-empty 2>/dev/null; printf '%s' "$?")
check "probe4 commit succeeds (control)" 0 "$probe4_rc"
assert "explicitly distrusted repo hook did NOT run" "" "$(cat hookmarker 2>/dev/null)"
git config --unset ais.trusted

# (5) .git/hooks/pre-push.local always runs AND receives stdin ref lines
cat > .git/hooks/pre-push.local <<'EOF'
#!/usr/bin/env bash
stdin=$(cat)
printf '%s' "$stdin" > stdin-captured
exit 0
EOF
chmod +x .git/hooks/pre-push.local
git push -q "$T/.git" feature/trust:refs/heads/feature/other 2>/dev/null
assert "chained local pre-push captured stdin ref line" "1" "$(grep -c 'feature/trust' stdin-captured 2>/dev/null | head -1)"

echo ""
if [ "$fail" -eq 0 ]; then echo "hook-config-trust: $pass passed, 0 failed"; exit 0
else echo "hook-config-trust: $pass passed, $fail FAILED"; exit 1; fi
