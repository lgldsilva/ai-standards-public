#!/usr/bin/env bash
# validate.sh — Full local validation gate (multi-linguagem).
# Detecta a stack do projeto e roda os gates apropriados.
# Source: ai-standards repo (Gitea). Install:
#   ln -sf ../../scripts/validate.sh .git/hooks/pre-push
#
# Configuração via env:
#   SONAR_TOKEN=sqa_xxx          Ativa Sonar preview
#   SONAR_ADMIN_TOKEN=sqa_xxx    Token com permissão admin p/ apagar o projeto
#                                preview ao final (token de análise NÃO apaga)
#   COVERAGE_MIN=90               Threshold mínimo de cobertura (default: 90; norm: core/50)
#   COVERAGE_PKGS="./..."         Pacotes de teste Go (default: ./internal/... ./pkg/...)
#   COVERAGE_EXCLUDE="..."        Exclusões do coverage (Go: regex paths)
#   SONAR_EXCLUSIONS="..."        Exclusões do Sonar
#   JAVA_HOME=...                 Para Sonar (JDK)
#   GOLANGCI_LINT_VERSION=v2.15.0 Pin do golangci-lint
#   GOVULNCHECK_VERSION=v1.9.0    Pin do govulncheck

set -uo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; GRAY='\033[0;90m'; NC='\033[0m'
FAIL=0
COVERAGE_MIN="${COVERAGE_MIN:-90}"

step() {
  # Gate runner: captures rc and flips FAIL=1 (the final exit aggregates it) —
  # deliberately called UNGUARDED from the stack cases (no `set -e` here, so a
  # failing gate must not abort the remaining steps; the FAIL flag is the gate).
  local label="$1"; shift
  printf "  %-30s" "$label"
  # Log único por run, em APPEND com cabeçalho por passo (antes cada step
  # truncava o log e o output do passo que falhou se perdia). NUNCA pipe no
  # comando: um `step … | tail` roda a função em subshell e o FAIL=1 se
  # perde (issue #136 — era o bug do gate de testes).
  {
    echo "── $label ──"
    "$@" 2>&1
    local rc=$?
    echo "(exit $rc)"
  } >>"/tmp/validate-${STACK:-x}.log" || true
  if [ "${rc:-1}" -eq 0 ]; then
    echo -e "${GREEN}✓${NC}"
  else
    echo -e "${RED}✘${NC}"
    FAIL=1
  fi
}

# ── Detectar stack ──────────────────────────────────────────────────────────
STACK=""; SUB=""
if [ -f go.mod ];                               then STACK="go"
elif [ -f pom.xml ];                            then STACK="java"; SUB="maven"
elif [ -f build.gradle ] || [ -f build.gradle.kts ]; then STACK="java"; SUB="gradle"
elif [ -f package.json ];                       then STACK="node"
elif [ -f Cargo.toml ];                         then STACK="rust"
elif [ -f Makefile ];                           then STACK="make"
elif [ -f CMakeLists.txt ];                     then STACK="cmake"
elif [ -f mix.exs ];                            then STACK="elixir"
elif [ -f requirements.txt ] || [ -f pyproject.toml ] || ls *.py &>/dev/null; then STACK="python"
else
  echo "🔍 Nenhuma stack reconhecida (go.mod/pom.xml/build.gradle/package.json/Cargo.toml/Makefile/etc)."
  echo "  Nada a validar."
  exit 0
fi

echo "🔍 Validation ($STACK) — $(date)"
echo ""
rm -f "/tmp/validate-${STACK}.log"

# ── Gates por stack ─────────────────────────────────────────────────────────
case "$STACK" in
  go)
    COV_PKGS="${COVERAGE_PKGS:-./internal/... ./pkg/...}"
    step "Build"           go build ./...
    step "Format"          bash -c 'out=$(gofmt -l .); [ -z "$out" ]'
    step "Vet"             go vet ./...
    step "Tests (race)"    go test -race -count=1 -coverprofile=/tmp/validate-cov.out $COV_PKGS
    step "Coverage ≥${COVERAGE_MIN}%" bash -c '
      [ -r /tmp/validate-cov.out ] || exit 1;
      pct=$(go tool cover -func=/tmp/validate-cov.out 2>/dev/null | awk '\''/^total:/ {gsub("%","",$3); print $3}'\'');
      [ -z "$pct" ] && exit 1;
      awk -v p="$pct" -v m="'$COVERAGE_MIN'" "BEGIN{ exit (p+0 < m+0) }"'
    step "Lint"            go run "github.com/golangci/golangci-lint/v2/cmd/golangci-lint@${GOLANGCI_LINT_VERSION:-v2.15.0}" run ./...
    step "gosec"           go run github.com/securego/gosec/v2/cmd/gosec@v2.27.1 -quiet -exclude=G204,G306,G703,G118 ./...
    # govulncheck sai com código não-zero (3) quando há vulnerabilidade afetando
    # o código — o gate é o exit status, não um grep na saída.
    step "Vulncheck"       go run "golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION:-v1.9.0}" ./...
    ;;

  java)
    if [ "$SUB" = "maven" ]; then
      step "Compile"        mvn compile -q
      step "Tests"          mvn test -q
      step "Checkstyle"     mvn checkstyle:check -q 2>/dev/null || echo "  checkstyle: SKIPPED"
      step "Spotless"       mvn spotless:check -q 2>/dev/null || echo "  spotless: SKIPPED"
    elif [ "$SUB" = "gradle" ]; then
      if [ -f ./gradlew ]; then
        step "Build"        ./gradlew build -q
        step "Tests"        ./gradlew test -q
        step "Lint"         ./gradlew check -q 2>/dev/null || echo "  lint: SKIPPED"
      else
        step "Build"        gradle build -q
        step "Tests"        gradle test -q
      fi
    fi
    ;;

  node)
    # GLM-4 fix: each gate fails EXPLICITLY — no chained fallback that turns a
    # failing lint/test/build into "SKIPPED". Missing-tool is detected first and
    # only that is SKIPPED; a present tool that fails fails the gate.
    if [ -x node_modules/.bin/eslint ] || command -v eslint >/dev/null 2>&1; then
      step "Lint"            npx eslint . --quiet
    else
      echo "  lint: SKIPPED (eslint not installed)"
    fi
    if [ -f package.json ] && node -e 'const p=require("./package.json"); process.exit(p.scripts && p.scripts.test ? 0 : 1)' 2>/dev/null; then
      step "Tests"           npm test --silent
    else
      echo "  tests: SKIPPED (no test script)"
    fi
    if [ -f package.json ] && node -e 'const p=require("./package.json"); process.exit(p.scripts && p.scripts.build ? 0 : 1)' 2>/dev/null; then
      step "Build"           npm run build
    else
      echo "  build: SKIPPED (no build script)"
    fi
    ;;

  rust)
    step "Build"           cargo build
    step "Format"          cargo fmt --check
    step "Lint"            cargo clippy -- -D warnings 2>/dev/null || cargo clippy 2>/dev/null || echo "  clippy: SKIPPED"
    step "Tests"           cargo test
    ;;

  make)
    step "Build"           make build 2>/dev/null || echo "  build: SKIPPED (sem target build)"
    step "Tests"           make test 2>/dev/null || echo "  tests: SKIPPED (sem target test)"
    step "Lint"            make lint 2>/dev/null || echo "  lint: SKIPPED (sem target lint)"
    ;;

  cmake)
    if command -v cmake >/dev/null 2>&1; then
      step "Configure"       cmake -B build
      step "Build"           cmake --build build
      step "Tests"           ctest --test-dir build
    else
      echo "  cmake: SKIPPED (cmake not installed)"
    fi
    ;;

  python)
    if python -c "import flake8" 2>/dev/null; then
      step "Lint"            python -m flake8 . --count --select=E9,F63,F7,F82 --show-source --statistics
    else
      echo "  lint: SKIPPED (flake8 not installed)"
    fi
    if command -v pytest >/dev/null 2>&1 || python -c "import pytest" 2>/dev/null; then
      step "Tests"           python -m pytest
    elif python -c "import unittest" 2>/dev/null && find . -name 'test*.py' | grep -q .; then
      step "Tests"           python -m unittest discover
    else
      echo "  tests: SKIPPED (no pytest or tests)"
    fi
    ;;
esac

echo ""

# ── Sonar preview (opcional) ──────────────────────────────────────────────
if [ -n "${SONAR_TOKEN:-}" ] && command -v sonar-scanner &>/dev/null; then
  echo "  SonarQube preview..."
  REPO=$(basename "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || echo "project")
  PROJECT_KEY="${REPO}-preview-$(date +%s)"
  SONAR_URL="${SONAR_URL:-${SONAR_HOST_URL:?set SONAR_URL or SONAR_HOST_URL — your SonarQube base URL (see ref/80-sonar-ce-ci.md)}}"
  SONAR_EXCLUSIONS="${SONAR_EXCLUSIONS:-}"

  # Token via env (SONAR_TOKEN) — NEVER via argv (ps would leak it).
  export SONAR_TOKEN
  sonar-scanner \
    -Dsonar.host.url="$SONAR_URL" \
    -Dsonar.projectKey="$PROJECT_KEY" \
    -Dsonar.projectName="${REPO}-preview" \
    -Dsonar.sources=. \
    -Dsonar.exclusions='**/*_test.go,**/node_modules/**,**/vendor/**' \
    -Dsonar.go.coverage.reportPaths=/tmp/validate-cov.out \
    -Dsonar.tests=. \
    -Dsonar.test.inclusions='**/*_test.go,**/*_test.ts,**/*Test.java,**/*_test.py' \
    -Dsonar.coverage.exclusions="$SONAR_EXCLUSIONS" \
    -Dsonar.scm.disabled=true \
    -Dsonar.qualitygate.wait=true > /tmp/validate-sonar.log 2>&1

  if grep -q "QUALITY GATE STATUS: PASSED" /tmp/validate-sonar.log; then
    echo -e "  SonarQube gate              ${GREEN}✓ PASSED${NC}"
  else
    echo -e "  SonarQube gate              ${RED}✘ FAILED${NC}"
    grep "QUALITY GATE" /tmp/validate-sonar.log || tail -2 /tmp/validate-sonar.log
    FAIL=1
  fi

  # O token de análise (SONAR_TOKEN) NÃO tem permissão para apagar projeto e
  # nunca autenticava como "admin:<token>" (issue #136). O cleanup é honesto:
  # exige um token admin dedicado, senão fica registrado como skipped.
  # Autenticação via header Basic (token como login, senha vazia) — a forma
  # `-u "$VAR:"` dispara a regra curl-auth-user do gitleaks mesmo sendo
  # referência de variável.
  if [ -n "${SONAR_ADMIN_TOKEN:-}" ]; then
    AUTH_B64="$(printf '%s:' "$SONAR_ADMIN_TOKEN" | base64 | tr -d '\n')"
    curl -s -X POST "$SONAR_URL/api/projects/delete" \
      -H "Authorization: Basic $AUTH_B64" -d "project=$PROJECT_KEY" &>/dev/null || true
    unset AUTH_B64
  else
    echo "  Sonar cleanup               SKIPPED (defina SONAR_ADMIN_TOKEN; token de análise não apaga projeto)"
  fi
  rm -f /tmp/validate-sonar.log
else
  echo "  SonarQube gate              SKIPPED (set SONAR_TOKEN + ter sonar-scanner)"
fi

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo -e "${GREEN}✅ ALL GATES PASSED${NC}"
else
  echo -e "${RED}❌ SOME GATES FAILED — check /tmp/validate-${STACK}.log${NC}"
fi
exit "$FAIL"
