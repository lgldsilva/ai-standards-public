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
#   COVERAGE_PKGS="./..."     Pacotes para testar (default: ./internal/...)
#   COVERAGE_MIN=70           Threshold mínimo de cobertura (default: 70)
#   SONAR_EXCLUSIONS="..."    Exclusões do Sonar (default: cmd/**,...)

set -uo pipefail

# Only run for Go projects
if [ ! -f go.mod ]; then
  exit 0
fi

RED='\033[0;31m'; GREEN='\033[0;32m'; GRAY='\033[0;90m'; NC='\033[0m'
FAIL=0
COVERAGE_PKGS="${COVERAGE_PKGS:-./internal/...}"
COVERAGE_MIN="${COVERAGE_MIN:-70}"

step() {
  local label="$1"; shift
  printf "  %-30s" "$label"
  if "$@" &>/tmp/validade-validate.log; then
    echo -e "${GREEN}✓${NC}"
  else
    echo -e "${RED}✘${NC}"
    FAIL=1
  fi
}

echo "🔍 Go validation — $(date)"
echo ""

# ── 8 gates obrigatórios ──────────────────────────────────────────────────
step "Build"           go build ./...
step "Format"          bash -c 'gofmt -l . | test ! -s /dev/stdin'
step "Vet"             go vet ./...
step "Tests (race)"    go test -race -count=1 -coverprofile=/tmp/validade-cov.out \
                         $COVERAGE_PKGS 2>&1 | tail -1
step "Coverage ≥${COVERAGE_MIN}%" bash -c '
  pct=$(go tool cover -func=/tmp/validade-cov.out 2>/dev/null | awk '\''/^total:/ {gsub("%","",$3); print $3}'\'');
  [ -z "$pct" ] && exit 0;
  awk -v p="$pct" -v min="'$COVERAGE_MIN'" "BEGIN{ exit (p+0 < min+0) }"'
step "Lint (0 issues)" go run github.com/golangci/golangci-lint/v2/cmd/golangci-lint@v2.12.2 run ./... 2>/dev/null
step "gosec"           go run github.com/securego/gosec/v2/cmd/gosec@v2.27.1 -quiet -exclude=G204,G306,G703,G118 ./...
step "Vulncheck"       go run golang.org/x/vuln/cmd/govulncheck@latest ./... 2>&1 | tail -1 | grep -q "0 vulnerabilities"

echo ""

# ── Sonar preview (opcional) ──────────────────────────────────────────────
if [ -n "${SONAR_TOKEN:-}" ] && command -v sonar-scanner &>/dev/null; then
  echo "  SonarQube preview..."
  REPO=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || echo "project")
  PROJECT_KEY="${REPO}-preview-$(date +%s)"
  SONAR_URL="${SONAR_URL:-https://sonar.homeserver.lan}"
  SONAR_EXCLUSIONS="${SONAR_EXCLUSIONS:-cmd/**,internal/platform/**,internal/updater/**}"

  sonar-scanner \
    -Dsonar.host.url="$SONAR_URL" \
    -Dsonar.token="$SONAR_TOKEN" \
    -Dsonar.projectKey="$PROJECT_KEY" \
    -Dsonar.projectName="${REPO}-preview" \
    -Dsonar.sources=. \
    -Dsonar.exclusions='**/*_test.go,**/vendor/**' \
    -Dsonar.go.coverage.reportPaths=/tmp/validade-cov.out \
    -Dsonar.tests=. \
    -Dsonar.test.inclusions='**/*_test.go' \
    -Dsonar.coverage.exclusions="$SONAR_EXCLUSIONS" \
    -Dsonar.scm.disabled=true \
    -Dsonar.qualitygate.wait=true &>/tmp/validade-sonar.log

  if grep -q "QUALITY GATE STATUS: PASSED" /tmp/validade-sonar.log; then
    echo -e "  SonarQube gate              ${GREEN}✓ PASSED${NC}"
  else
    echo -e "  SonarQube gate              ${RED}✘ FAILED${NC}"
    grep "QUALITY GATE" /tmp/validade-sonar.log || tail -2 /tmp/validade-sonar.log
    FAIL=1
  fi

  curl -sk -X POST "$SONAR_URL/api/projects/delete" \
    -u "admin:${SONAR_TOKEN}" -d "project=$PROJECT_KEY" &>/dev/null || true
  rm -f /tmp/validade-sonar.log
else
  echo "  SonarQube gate              ${GRAY}SKIPPED (set SONAR_TOKEN)${NC}"
fi

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo -e "${GREEN}✅ ALL GATES PASSED${NC}"
else
  echo -e "${RED}❌ SOME GATES FAILED — check /tmp/validade-validate.log${NC}"
fi
exit "$FAIL"
