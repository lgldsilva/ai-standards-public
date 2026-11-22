#!/usr/bin/env bash
# validate-go.sh — Full local validation gate for Go projects.
# Source: ai-standards repo (Gitea). Install:
#   ln -sf $PWD/scripts/validate-go.sh .git/hooks/pre-push
#
# 8 gates + Sonar preview opcional.
# Exit code: 0 = all green, 1 = something failed.
#
# Configuração via env:
#   SONAR_TOKEN=sqa_xxx       Ativa Sonar preview
#   SONAR_ADMIN_TOKEN=squ_xxx Token de usuário admin para apagar o projeto efêmero
#   COVERAGE_PKGS="./..."     Pacotes para testar (default: ./internal/...)
#   COVERAGE_MIN=90           Threshold mínimo de cobertura (default: 90; norm: core/50)
#   SONAR_EXCLUSIONS="..."    Exclusões do Sonar (default: cmd/**,...)
#   GOLANGCI_LINT_VERSION=v2.15.0  Pin do golangci-lint (precisa ler o export data do Go local)
#   GOVULNCHECK_VERSION=v1.9.0     Pin do govulncheck
#   VALIDATE_GO_LOG=$TMPDIR/validade-validate.log  Log acumulado de todos os gates

set -uo pipefail

# Only run for Go projects
if [ ! -f go.mod ]; then
  exit 0
fi

RED='\033[0;31m'; GREEN='\033[0;32m'; GRAY='\033[0;90m'; NC='\033[0m'
FAIL=0
COVERAGE_PKGS="${COVERAGE_PKGS:-./internal/...}"
COVERAGE_MIN="${COVERAGE_MIN:-90}"
GOLANGCI_LINT_VERSION="${GOLANGCI_LINT_VERSION:-v2.15.0}"
GOVULNCHECK_VERSION="${GOVULNCHECK_VERSION:-v1.9.0}"
LOG="${VALIDATE_GO_LOG:-${TMPDIR:-/tmp}/validade-validate.log}"
: > "$LOG" || { echo "validate-go: cannot write log $LOG" >&2; exit 1; }
# Per-run coverage profile: concurrent runs (two worktrees) must not share it.
COV="$(mktemp "${TMPDIR:-/tmp}/validade-cov.XXXXXX")" || exit 1
trap 'rm -f "$COV"' EXIT

# step LABEL CMD... — runs CMD in this shell (never in a pipeline, or FAIL=1
# would be lost in a subshell) and appends its output to $LOG under a header.
step() {
  local label="$1"; shift
  printf "  %-30s" "$label"
  printf '=== %s ===\n' "$label" >>"$LOG"
  if "$@" >>"$LOG" 2>&1; then
    echo -e "${GREEN}✓${NC}"
  else
    echo -e "${RED}✘${NC}"
    FAIL=1
  fi
}

# Fails on gofmt errors or any unformatted file. (`gofmt -l . | test ! -s
# /dev/stdin` stat'ed the pipe, so it raced gofmt and never failed.)
# shellcheck disable=SC2329 # invoked through step()
gate_format() {
  local out
  out="$(gofmt -l .)" || return 1
  [ -z "$out" ] || { printf 'unformatted:\n%s\n' "$out"; return 1; }
}

# Fails when the profile is missing/unreadable instead of passing silently.
# shellcheck disable=SC2329 # invoked through step()
gate_coverage() {
  local pct
  pct="$(go tool cover -func="$COV" | awk '/^total:/ {gsub("%","",$3); print $3}')"
  [ -n "$pct" ] || { echo "no coverage total in $COV"; return 1; }
  echo "total ${pct}% (min ${COVERAGE_MIN}%)"
  awk -v p="$pct" -v min="$COVERAGE_MIN" 'BEGIN{ exit (p+0 < min+0) }'
}

echo "🔍 Go validation — $(date)"
echo ""

# ── 8 gates obrigatórios ──────────────────────────────────────────────────
step "Build"           go build ./...
step "Format"          gate_format
step "Vet"             go vet ./...
# shellcheck disable=SC2086 # COVERAGE_PKGS is a space-separated pattern list
step "Tests (race)"    go test -race -count=1 -coverprofile="$COV" \
                         $COVERAGE_PKGS
step "Coverage ≥${COVERAGE_MIN}%" gate_coverage
step "Lint (0 issues)" go run "github.com/golangci/golangci-lint/v2/cmd/golangci-lint@${GOLANGCI_LINT_VERSION}" run ./...
step "gosec"           go run github.com/securego/gosec/v2/cmd/gosec@v2.27.1 -quiet -exclude=G204,G306,G703,G118 ./...
# govulncheck exits non-zero (3) when the code is affected by a vulnerability.
step "Vulncheck"       go run "golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION}" ./...

echo ""

# ── Sonar preview (opcional) ──────────────────────────────────────────────
if [ -n "${SONAR_TOKEN:-}" ] && command -v sonar-scanner &>/dev/null; then
  echo "  SonarQube preview..."
  REPO=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || echo "project")
  PROJECT_KEY="${REPO}-preview-$(date +%s)"
  SONAR_URL="${SONAR_URL:-${SONAR_HOST_URL:?set SONAR_URL or SONAR_HOST_URL — your SonarQube base URL (see ref/80-sonar-ce-ci.md)}}"
  SONAR_EXCLUSIONS="${SONAR_EXCLUSIONS:-cmd/**,internal/platform/**,internal/updater/**}"

  # Token via env — NEVER via argv (ps would leak it).
  export SONAR_TOKEN
  sonar-scanner \
    -Dsonar.host.url="$SONAR_URL" \
    -Dsonar.projectKey="$PROJECT_KEY" \
    -Dsonar.projectName="${REPO}-preview" \
    -Dsonar.sources=. \
    -Dsonar.exclusions='**/*_test.go,**/vendor/**' \
    -Dsonar.go.coverage.reportPaths="$COV" \
    -Dsonar.tests=. \
    -Dsonar.test.inclusions='**/*_test.go' \
    -Dsonar.coverage.exclusions="$SONAR_EXCLUSIONS" \
    -Dsonar.scm.disabled=true \
    -Dsonar.qualitygate.wait=true > /tmp/validade-sonar.log 2>&1

  if grep -q "QUALITY GATE STATUS: PASSED" /tmp/validade-sonar.log; then
    echo -e "  SonarQube gate              ${GREEN}✓ PASSED${NC}"
  else
    echo -e "  SonarQube gate              ${RED}✘ FAILED${NC}"
    grep "QUALITY GATE" /tmp/validade-sonar.log || tail -2 /tmp/validade-sonar.log
    FAIL=1
  fi

  # Deleting needs Administer on the project: a GLOBAL_ANALYSIS token cannot.
  # SONAR_ADMIN_TOKEN (user token of an admin) does the cleanup when set.
  # Header via stdin (@-) — never on the command line (argv leak).
  auth_header="Authorization: Bearer ${SONAR_ADMIN_TOKEN:-$SONAR_TOKEN}"
  code=$(printf '%s' "$auth_header" | curl -s --max-time 30 -o /dev/null -w '%{http_code}' -X POST "$SONAR_URL/api/projects/delete" \
    -H @- -d "project=$PROJECT_KEY" || true)
  if [ "$code" != "204" ]; then
    echo -e "  ${RED}⚠ ephemeral project $PROJECT_KEY left on Sonar (delete HTTP $code; set SONAR_ADMIN_TOKEN)${NC}"
  fi
  rm -f /tmp/validade-sonar.log
else
  echo -e "  SonarQube gate              ${GRAY}SKIPPED (set SONAR_TOKEN)${NC}"
fi

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo -e "${GREEN}✅ ALL GATES PASSED${NC}"
else
  echo -e "${RED}❌ SOME GATES FAILED — check $LOG${NC}"
fi
exit "$FAIL"
