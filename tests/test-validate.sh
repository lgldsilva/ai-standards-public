#!/usr/bin/env bash
# test-validate.sh — scripts/validate.sh gate semantics, with a stub `go`.
#  (a) all gates green → exit 0, every gate reports a ✓ line
#  (b) failing tests → exit 1 (was lost: `step … | tail` ran in a subshell)
#  (c) govulncheck finding → exit 1 (was lost; grep matched nothing real)
#  (d) lint failure → exit 1
#  (e) coverage below COVERAGE_MIN → exit 1
#  (h) unformatted file → exit 1 (old gate raced on /dev/stdin stat)
#  (i) missing/unreadable coverage profile → exit 1 (old gate passed silently)
#  (p) govulncheck/golangci-lint are pinned (no @latest), lint pin ≥ v2.15.0
#  (s1) Sonar cleanup prints SKIPPED when SONAR_ADMIN_TOKEN is absent
#  (s2) Sonar cleanup calls projects/delete with the ADMIN token (not analysis)
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT

pass=0; fail=0
check() { # description  expected  actual
  if [ "$2" = "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected '$2', got '$3')"; fail=$((fail+1)); fi
}

mkdir -p "$T/bin" "$T/proj"
cat > "$T/bin/go" <<'EOF'
#!/usr/bin/env bash
echo "go $*" >> "$STUB_LOG"
case "$1" in
  test)
    if [ "${STUB_FAIL:-}" = test ]; then echo "--- FAIL: TestStub"; echo "FAIL"; exit 1; fi
    # go test real escreve o coverprofile em caso de sucesso.
    printf 'mode: set\nx.go:1.1,2.2 1 1\n' > "${GOCOVERFILE:-/tmp/validate-cov.out}"
    echo "ok  	stub	0.1s	coverage: 95.0% of statements" ;;
  tool)
    if [ "${STUB_FAIL:-}" = nocover ]; then echo "cover: open profile: no such file" >&2; exit 2; fi
    printf 'total:\t(statements)\t%s%%\n' "${STUB_COVER:-95.0}" ;;
  run)
    case "$2" in
      *govulncheck*)
        if [ "${STUB_FAIL:-}" = vuln ]; then
          echo "Your code is affected by 1 vulnerability from 1 module."; exit 3
        fi
        echo "No vulnerabilities found." ;;
      *golangci-lint*)
        if [ "${STUB_FAIL:-}" = lint ]; then echo "x.go:1:1: stub issue"; exit 1; fi
        echo "0 issues." ;;
      *gosec*) echo "0 issues." ;;
    esac ;;
esac
exit 0
EOF
cat > "$T/bin/gofmt" <<'EOF'
#!/usr/bin/env bash
if [ "${STUB_FAIL:-}" = fmt ]; then sleep 0.3; echo "x.go"; fi
exit 0
EOF
cat > "$T/bin/sonar-scanner" <<'EOF'
#!/usr/bin/env bash
echo "INFO: QUALITY GATE STATUS: PASSED"
exit 0
EOF
cat > "$T/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CURL_LOG"
exit 0
EOF
chmod +x "$T/bin/go" "$T/bin/gofmt" "$T/bin/sonar-scanner" "$T/bin/curl"
printf 'module stub\n\ngo 1.27\n' > "$T/proj/go.mod"

export STUB_LOG="$T/calls.log" CURL_LOG="$T/curl.log"
run() { # env assignments... → sets OUT and RC
  rm -f /tmp/validate-cov.out /tmp/validate-go.log
  OUT="$(cd "$T/proj" && env -u SONAR_TOKEN -u SONAR_ADMIN_TOKEN -u COVERAGE_MIN -u COVERAGE_PKGS \
    SONAR_URL="http://sonar.stub" \
    PATH="$T/bin:$PATH" "$@" bash "$AIS/scripts/validate.sh" 2>&1)"
  RC=$?
}

run STUB_FAIL=
check "(a) all green exits 0" 0 "$RC"
check "(a) Format reports ✓" 1 "$(printf '%s\n' "$OUT" | grep -c 'Format.*✓')"
check "(a) Tests reports ✓" 1 "$(printf '%s\n' "$OUT" | grep -c 'Tests (race).*✓')"
check "(a) Vulncheck reports ✓" 1 "$(printf '%s\n' "$OUT" | grep -c 'Vulncheck.*✓')"
check "(a) ALL GATES PASSED printed" 1 "$(printf '%s\n' "$OUT" | grep -c 'ALL GATES PASSED')"

run STUB_FAIL=test
check "(b) failing tests exit 1" 1 "$RC"
check "(b) log keeps the failing test output" 1 "$(grep -c -- '--- FAIL: TestStub' /tmp/validate-go.log 2>/dev/null || true)"

run STUB_FAIL=vuln
check "(c) govulncheck finding exits 1" 1 "$RC"

run STUB_FAIL=lint
check "(d) lint failure exits 1" 1 "$RC"

run STUB_FAIL= STUB_COVER=50.0 COVERAGE_MIN=90
check "(e) coverage below floor exits 1" 1 "$RC"

run STUB_FAIL=fmt
check "(h) unformatted file exits 1" 1 "$RC"

run STUB_FAIL=nocover
check "(i) missing coverage profile exits 1" 1 "$RC"

govpin="$(grep -o 'govulncheck@[^ ]*' "$STUB_LOG" | head -1)"
check "(p) govulncheck pinned (no @latest): $govpin" 0 "$(grep -c 'govulncheck@latest' "$STUB_LOG")"
lintpin="$(grep -o 'golangci-lint@v[0-9.]*' "$STUB_LOG" | head -1 | sed 's/.*@v//')"
lowest="$(printf '%s\n2.15.0\n' "$lintpin" | sort -V | head -1)"
check "(p) golangci-lint pin v$lintpin ≥ v2.15.0" "2.15.0" "$lowest"

: > "$CURL_LOG"
run STUB_FAIL= SONAR_TOKEN=stub-analysis
check "(s1) cleanup SKIPPED without admin token" 1 "$(printf '%s\n' "$OUT" | grep -c 'Sonar cleanup.*SKIPPED')"
check "(s1) no delete call was made" 0 "$(wc -l < "$CURL_LOG" | tr -d ' ')"

: > "$CURL_LOG"
run STUB_FAIL= SONAR_TOKEN=stub-analysis SONAR_ADMIN_TOKEN=stub-admin
check "(s2) delete called on projects/delete" 1 "$(grep -c 'projects/delete' "$CURL_LOG")"
admin_b64="$(printf 'stub-admin:' | base64 | tr -d '\n')"
check "(s2) delete uses the ADMIN token" 1 "$(grep -c -- "Authorization: Basic $admin_b64" "$CURL_LOG")"
check "(s2) analysis token never used for delete" 0 "$(grep -c 'stub-analysis' "$CURL_LOG")"

echo "  validate: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
