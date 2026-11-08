#!/usr/bin/env bash
# bootstrap.sh — initial ai-standards installation on a machine (macOS/Linux/WSL/Git Bash).
# Idempotent: can run multiple times.
set -euo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "== ai-standards bootstrap =="
echo "source: $AIS_HOME   ($(uname -s))"

# 1) Global git hooks.
# A relay-bundle install may land on an image without git: nothing to hook
# there yet, and the rest of the bootstrap still applies.
if command -v git >/dev/null 2>&1; then
  echo "→ configuring global git hooks (core.hooksPath)"
  git config --global core.hooksPath "$AIS_HOME/git-hooks"
  git config --global init.defaultBranch main
else
  echo "→ git not found — global git hooks skipped (run bootstrap again after installing git)"
fi
chmod +x "$AIS_HOME"/git-hooks/* "$AIS_HOME"/bin/*.sh 2>/dev/null || true

# 2) standards.env from example, keeping only the components this network
#    reaches (off the LAN the internal Sonar is commented out).
if [ ! -f "$AIS_HOME/standards.env" ] && [ -f "$AIS_HOME/standards.env.example" ]; then
  echo "→ probing internal components (network profile)"
  if ! "$AIS_HOME/bin/network-profile.sh" --write-env; then
    cp "$AIS_HOME/standards.env.example" "$AIS_HOME/standards.env"
    echo "→ created standards.env (edit with the actual Sonar host)"
  fi
fi

# 3) Propagates instructions to the present agents.
echo "→ propagating instructions to agents"
"$AIS_HOME/bin/sync-agents.sh"

# 4) Periodic pull scheduling (unless AIS_NO_SCHEDULE=1).
if [ "${AIS_NO_SCHEDULE:-0}" != "1" ]; then
  echo "→ scheduling periodic pull (${AIS_SCHEDULE:-daily})"
  "$AIS_HOME/bin/install-schedule.sh" "${AIS_SCHEDULE:-daily}" || \
    echo "  (could not schedule automatically; schedule update.sh manually)"
else
  echo "→ AIS_NO_SCHEDULE=1: skipping automatic scheduling"
fi

# 5) Diagnostics.
echo
"$AIS_HOME/bin/doctor.sh"

cat <<EOF

✅ bootstrap complete.
Optional next steps:
  • Edit $AIS_HOME/standards.env with the actual hosts.
  • Optional token tools: see ref/20-tokens.md (RTK).
  • Reschedule/stop pull:  bin/install-schedule.sh <min>   |   bin/install-schedule.sh off
EOF
