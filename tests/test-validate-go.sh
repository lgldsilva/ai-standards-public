#!/usr/bin/env bash
# test-validate-go.sh — scripts/validate-go.sh gate semantics, with a stub `go`.
#  (a) all gates green → exit 0, every gate (incl. Vulncheck) reports a line
#  (b) failing tests → exit 1 (was lost inside a pipeline subshell)
#  (c) govulncheck finding → exit 1 (was lost inside a pipeline subshell)
#  (d) lint failure → exit 1
#  (e) coverage below COVERAGE_MIN → exit 1
#  (f) the log keeps the failing step's output even when later steps pass
#  (g) golangci-lint pin is new enough to read Go 1.27 export data (≥ v2.15.0)
#  (h) unformatted file → exit 1, even when gofmt writes late (old gate raced)
#  (i) missing/unreadable coverage profile → exit 1 (old gate passed)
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
    esac ;;
esac
exit 0
EOF
cat > "$T/bin/gofmt" <<'EOF'
#!/usr/bin/env bash
if [ "${STUB_FAIL:-}" = fmt ]; then sleep 0.3; echo "x.go"; fi
exit 0
EOF
chmod +x "$T/bin/go" "$T/bin/gofmt"
printf 'module stub\n\ngo 1.27\n' > "$T/proj/go.mod"

export STUB_LOG="$T/calls.log" VALIDATE_GO_LOG="$T/validate.log"
run() { # env assignments... → sets OUT and RC
  OUT="$(cd "$T/proj" && env -u SONAR_TOKEN -u SONAR_ADMIN_TOKEN -u COVERAGE_MIN -u COVERAGE_PKGS \
    -u GOLANGCI_LINT_VERSION -u GOVULNCHECK_VERSION PATH="$T/bin:$PATH" "$@" bash "$AIS/scripts/validate-go.sh" 2>&1)"
  RC=$?
}

run STUB_FAIL=
check "(a) all green exits 0" 0 "$RC"
check "(a) Vulncheck reports a result line" 1 "$(printf '%s\n' "$OUT" | grep -c 'Vulncheck.*✓')"
check "(a) Tests reports a result line" 1 "$(printf '%s\n' "$OUT" | grep -c 'Tests (race).*✓')"

run STUB_FAIL=test
check "(b) failing tests exit 1" 1 "$RC"
check "(f) log keeps the failing test output" 1 "$(grep -c -- '--- FAIL: TestStub' "$VALIDATE_GO_LOG")"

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

pin="$(grep -o 'golangci-lint@v[0-9.]*' "$STUB_LOG" | head -1 | sed 's/.*@v//')"
lowest="$(printf '%s\n2.15.0\n' "$pin" | sort -V | head -1)"
check "(g) golangci-lint pin v$pin ≥ v2.15.0" "2.15.0" "$lowest"

echo "  validate-go: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
