#!/usr/bin/env bash
# doctor.sh — diagnóstico do ai-standards nesta máquina.
set -uo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

c_g=$'\033[32m'; c_y=$'\033[33m'; c_r=$'\033[31m'; c_x=$'\033[0m'; [ -t 1 ] || { c_g=''; c_y=''; c_r=''; c_x=''; }
ok()   { printf '  %s✓%s %s\n' "$c_g" "$c_x" "$*"; }
warn() { printf '  %s!%s %s\n' "$c_y" "$c_x" "$*"; }
bad()  { printf '  %s✗%s %s\n' "$c_r" "$c_x" "$*"; }

echo "== ai-standards doctor ($(uname -s)) =="
echo "fonte: $AIS_HOME"

echo; echo "Hooks git globais:"
hp="$(git config --global --get core.hooksPath || true)"
if [ "$hp" = "$AIS_HOME/git-hooks" ]; then ok "core.hooksPath → $hp"
elif [ -n "$hp" ]; then warn "core.hooksPath aponta para outro lugar: $hp"
else bad "core.hooksPath não setado (rode bootstrap.sh)"; fi
db="$(git config --global --get init.defaultBranch || true)"
[ "$db" = "main" ] && ok "init.defaultBranch = main" || warn "init.defaultBranch = '${db:-<vazio>}' (esperado: main)"

echo; echo "Propagação para agentes (sync --check):"
"$AIS_HOME/bin/sync-agents.sh" --check || warn "há drift — rode sync-agents.sh"

echo; echo "Ferramentas opcionais de tokens:"
command -v rtk     >/dev/null 2>&1 && ok "rtk presente" || warn "rtk ausente (opcional — github.com/rtk-ai/rtk)"
command -v caveman >/dev/null 2>&1 && ok "caveman presente" || warn "caveman ausente (opcional — github.com/juliusbrussee/caveman)"

echo; echo "Gates de qualidade (standards.env):"
if [ -f "$AIS_HOME/standards.env" ]; then
  # shellcheck disable=SC1091
  . "$AIS_HOME/standards.env"
  [ -n "${SONAR_HOST_URL:-}" ] && ok "SONAR_HOST_URL=$SONAR_HOST_URL" || warn "SONAR_HOST_URL não definido"
  [ -n "${DEPCHECK_NVD_PROXY:-}" ] && ok "DEPCHECK_NVD_PROXY=$DEPCHECK_NVD_PROXY" || warn "DEPCHECK_NVD_PROXY não definido"
  ok "COVERAGE_MIN=${COVERAGE_MIN:-90}"
else
  warn "standards.env ausente — gates locais degradam para aviso (CI é a barreira final)"
fi
echo; echo "Fim."
