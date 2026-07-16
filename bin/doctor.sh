#!/usr/bin/env bash
# doctor.sh — diagnostics for ai-standards on this machine.
set -uo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

c_g=$'\033[32m'; c_y=$'\033[33m'; c_r=$'\033[31m'; c_x=$'\033[0m'; [ -t 1 ] || { c_g=''; c_y=''; c_r=''; c_x=''; }
ok()   { printf '  %s✓%s %s\n' "$c_g" "$c_x" "$*"; }
warn() { printf '  %s!%s %s\n' "$c_y" "$c_x" "$*"; }
bad()  { printf '  %s✗%s %s\n' "$c_r" "$c_x" "$*"; }

echo "== ai-standards doctor ($(uname -s)) =="
echo "source: $AIS_HOME"

echo; echo "Global git hooks:"
hp="$(git config --global --get core.hooksPath || true)"
if [ "$hp" = "$AIS_HOME/git-hooks" ]; then ok "core.hooksPath → $hp"
elif [ -n "$hp" ]; then warn "core.hooksPath points elsewhere: $hp"
else bad "core.hooksPath not set (run bootstrap.sh)"; fi
db="$(git config --global --get init.defaultBranch || true)"
[ "$db" = "main" ] && ok "init.defaultBranch = main" || warn "init.defaultBranch = '${db:-<empty>}' (expected: main)"

echo; echo "Agent propagation (sync --check):"
"$AIS_HOME/bin/sync-agents.sh" --check || warn "drift detected — run sync-agents.sh"

echo; echo "Optional token tools:"
command -v rtk     >/dev/null 2>&1 && ok "rtk present" || warn "rtk missing (optional — github.com/rtk-ai/rtk)"
command -v caveman >/dev/null 2>&1 && ok "caveman present" || warn "caveman missing (optional — github.com/juliusbrussee/caveman)"

echo; echo "Quality gates (standards.env):"
if [ -f "$AIS_HOME/standards.env" ]; then
  # shellcheck disable=SC1091
  . "$AIS_HOME/standards.env"
  [ -n "${SONAR_HOST_URL:-}" ] && ok "SONAR_HOST_URL=$SONAR_HOST_URL" || warn "SONAR_HOST_URL not set"
  [ -n "${DEPCHECK_NVD_PROXY:-}" ] && ok "DEPCHECK_NVD_PROXY=$DEPCHECK_NVD_PROXY" || warn "DEPCHECK_NVD_PROXY not set"
  ok "COVERAGE_MIN=${COVERAGE_MIN:-90}"
else
  warn "standards.env missing — local gates degrade to warning (CI is the final barrier)"
fi
echo; echo "Done."
