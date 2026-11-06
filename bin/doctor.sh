#!/usr/bin/env bash
# doctor.sh — diagnostics for ai-standards on this machine.
set -uo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# cron / launchd / SSH often ship PATH=/usr/bin:/bin — Homebrew and
# ~/.local/bin then look "missing" (false doctor warnings on macOS).
PATH="${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:/home/linuxbrew/.linuxbrew/bin:${PATH}"
export PATH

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

# Third-party hook installers (lefthook, husky, pre-commit) write into the
# directory core.hooksPath points at — which is OURS. When that happens the
# ai-standards hooks are silently replaced and 'no direct commit to main' /
# 'pull-before-commit' stop working, with no error anywhere.
if git -C "$AIS_HOME" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if git -C "$AIS_HOME" diff --quiet HEAD -- git-hooks/ 2>/dev/null; then
    ok "git-hooks/ match HEAD (not clobbered)"
  else
    bad "git-hooks/ differ from HEAD — the ai-standards hooks were overwritten."
    git -C "$AIS_HOME" diff --name-only HEAD -- git-hooks/ | sed 's/^/      /'
    bad "Likely cause: 'lefthook install' / 'husky install' in another repo."
    bad "Fix: git -C $AIS_HOME restore --source=HEAD -- git-hooks/"
    bad "Then use a chained local hook instead (see core/30-git-workflow.md §6)."
  fi
  # Stray files a hook installer may have dropped next to ours.
  for stray in "$AIS_HOME"/git-hooks/*.old "$AIS_HOME"/git-hooks/prepare-commit-msg; do
    [ -e "$stray" ] || continue
    git -C "$AIS_HOME" ls-files --error-unmatch "${stray#"$AIS_HOME/"}" >/dev/null 2>&1 \
      || warn "untracked file in git-hooks/: ${stray#"$AIS_HOME/"} (left by a hook installer?)"
  done
fi

echo; echo "Shellcheck (hooks + bin):"
if command -v shellcheck >/dev/null 2>&1; then
  sc_fail=0
  for f in "$AIS_HOME"/git-hooks/_lib.sh "$AIS_HOME"/git-hooks/pre-commit \
           "$AIS_HOME"/git-hooks/pre-push "$AIS_HOME"/git-hooks/commit-msg \
           "$AIS_HOME"/bin/*.sh; do
    [ -f "$f" ] || continue
    if ! shellcheck -x --severity=warning "$f" >/dev/null 2>&1; then
      warn "shellcheck issues: ${f#"$AIS_HOME/"}"; sc_fail=1
    fi
  done
  [ "$sc_fail" -eq 0 ] && ok "shellcheck clean (git-hooks + bin/*.sh)"
else
  warn "shellcheck missing — install to lint the hooks/bin scripts"
fi

echo; echo "Agent propagation (sync --check):"
"$AIS_HOME/bin/sync-agents.sh" --check || warn "drift detected — run sync-agents.sh"

# Vendor coding CLIs are installed by curl|bash scripts that write into
# ~/.local/bin. When the installer itself is saved at the binary path it
# self-detects as "already installed", exits 0, and the command is dead while
# looking installed. Read-only structural audit; Tier B can be a legitimate
# launcher, so this warns instead of failing.
echo; echo "CLI binaries on PATH (installer-in-bin, broken/shadowed links):"
if [ -x "$AIS_HOME/bin/audit-cli-binaries.sh" ]; then
  audit_out="$("$AIS_HOME/bin/audit-cli-binaries.sh" 2>&1)"; audit_rc=$?
  if [ "$audit_rc" -eq 0 ]; then
    ok "$(printf '%s' "$audit_out" | tail -1)"
  else
    hard=$(printf '%s\n' "$audit_out" | grep -cE '^(INSTALLER-A|PROBE|BROKEN)\s' || true)
    soft=$(printf '%s\n' "$audit_out" | grep -cE '^(INSTALLER-B|SHADOW)\s' || true)
    if [ "${hard:-0}" -gt 0 ]; then bad "$hard hard finding(s) (installer-in-bin / broken link)"; fi
    if [ "${soft:-0}" -gt 0 ]; then warn "$soft soft finding(s) (needs human confirmation)"; fi
    printf '%s\n' "$audit_out" | grep -E '^(INSTALLER-A|PROBE|BROKEN)\s' | sed 's/^/      /'
    warn "See ref/15-cli-install-hygiene.md (run with --probe for behavioural proof)"
  fi
else
  warn "bin/audit-cli-binaries.sh missing or not executable"
fi

echo; echo "Optional token tools:"
command -v rtk     >/dev/null 2>&1 && ok "rtk present" || warn "rtk missing (optional — github.com/rtk-ai/rtk)"

echo; echo "Network profile (bin/network-profile.sh):"
if [ -x "$AIS_HOME/bin/network-profile.sh" ]; then
  while IFS= read -r l; do
    case "$l" in
      profile:*) ok "$l" ;;
      *" unreachable") warn "$l — its gates degrade to warning" ;;
      *) ok "$l" ;;
    esac
  done < <("$AIS_HOME/bin/network-profile.sh")
else
  warn "bin/network-profile.sh missing or not executable"
fi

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
