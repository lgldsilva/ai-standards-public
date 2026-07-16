#!/usr/bin/env bash
# _lib.sh — shared functions for ai-standards git hooks.
# NOT a hook; sourced by hooks (pre-commit, pre-push, commit-msg).

# Colors (disabled if not a TTY)
if [ -t 2 ]; then
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
  C_RED=''; C_YEL=''; C_GRN=''; C_DIM=''; C_RST=''
fi

ais_info()  { printf '%s[ai-standards]%s %s\n'      "$C_DIM" "$C_RST" "$*" >&2; }
ais_warn()  { printf '%s[ai-standards]%s ⚠️  %s\n'  "$C_YEL" "$C_RST" "$*" >&2; }
ais_error() { printf '%s[ai-standards]%s ❌ %s\n'   "$C_RED" "$C_RST" "$*" >&2; }
ais_ok()    { printf '%s[ai-standards]%s ✅ %s\n'   "$C_GRN" "$C_RST" "$*" >&2; }

# Loads standards.env, if it exists (Sonar/depcheck/coverage/skip variables).
# AI_STANDARDS_HOME overrides the path (testing and custom installs).
# IMPORTANT: always returns 0 — under `set -e`, ending with a false test ([ -f ] && ...)
# would make the function return 1 and silently abort the hook.
ais_load_env() {
  local home="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}"
  local cfg="$home/standards.env"
  # shellcheck disable=SC1090
  if [ -f "$cfg" ]; then . "$cfg"; fi
  return 0
}

# Loads optional per-repo overrides from <repo>/.ai-standards.env (committed).
# Call after the worktree root is known. Overrides global standards.env for
# coverage scope (COVER_PKGS / COVERAGE_PKGS / COVERAGE_MIN / COVERAGE_EXCLUDE).
#
# Security: AI_STANDARDS_ALLOW_SKIP from the repo file is IGNORED — skip opt-in
# must stay in the human-owned global standards.env only.
ais_load_repo_env() {
  local root="${1:-}"
  if [ -z "$root" ]; then
    root="$(ais_repo_root 2>/dev/null)" || return 0
  fi
  local cfg="$root/.ai-standards.env"
  if [ ! -f "$cfg" ]; then
    return 0
  fi
  local saved_allow="${AI_STANDARDS_ALLOW_SKIP:-}"
  # shellcheck disable=SC1090
  . "$cfg"
  # Repo cannot authorize hook skip.
  if [ "${AI_STANDARDS_ALLOW_SKIP:-}" != "$saved_allow" ]; then
    ais_warn "ignoring AI_STANDARDS_ALLOW_SKIP from .ai-standards.env (global standards.env only)"
    AI_STANDARDS_ALLOW_SKIP="$saved_allow"
  fi
  ais_info "repo config: $cfg"
  return 0
}

# Effective Go coverage package list for the pre-push floor.
# COVER_PKGS (preferred) or COVERAGE_PKGS — space-separated go test patterns.
ais_go_cover_pkgs() {
  if [ -n "${COVER_PKGS:-}" ]; then
    printf '%s' "$COVER_PKGS"
    return 0
  fi
  if [ -n "${COVERAGE_PKGS:-}" ]; then
    printf '%s' "$COVERAGE_PKGS"
    return 0
  fi
  return 0
}

# Root of the current repository (worktree top-level).
ais_repo_root() { git rev-parse --show-toplevel 2>/dev/null; }

# Escape hatch to skip a hook — ONLY with explicit authorization.
#
# AI_STANDARDS_SKIP=1 alone is NOT enough (agents often set this themselves).
# Requires ALL:
#   1) AI_STANDARDS_ALLOW_SKIP=1  in standards.env (human opt-in, gitignored)
#   2) AI_STANDARDS_SKIP=1        in the command
#   3) AI_STANDARDS_SKIP_REASON   non-empty, ≥ 15 chars (audit trail)
#
# Return codes (for the hook to call via ais_handle_skip):
#   0 = skip authorized → hook must exit 0 without running checks
#   1 = skip NOT requested → run normal checks
#   2 = skip requested but NOT authorized → hook must abort (exit 1)
#
# Example (human authorized in standards.env beforehand):
#   AI_STANDARDS_SKIP=1 \
#   AI_STANDARDS_SKIP_REASON="emergency: runner offline, CI will validate #123" \
#   git push
#
# Agents: NEVER set ALLOW_SKIP or SKIP without explicit user order
# in the current prompt (not in generic docs). See core/80-ia-coding.md.
ais_skip() {
  local hook="${1:-hook}"
  local want="${AI_STANDARDS_SKIP:-0}"
  local allow="${AI_STANDARDS_ALLOW_SKIP:-0}"
  local reason="${AI_STANDARDS_SKIP_REASON:-}"

  # Nothing requested → run normal checks.
  if [ "$want" != "1" ] && [ "$want" != "true" ] && [ "$want" != "yes" ]; then
    return 1
  fi

  # Pediu skip sem opt-in humano no standards.env → ABORTA o git cmd.
  if [ "$allow" != "1" ] && [ "$allow" != "true" ] && [ "$allow" != "yes" ]; then
    ais_error "AI_STANDARDS_SKIP=$want rejected for '$hook'."
    ais_error "Skip only works if the human authorized it in standards.env:"
    ais_error "  AI_STANDARDS_ALLOW_SKIP=1"
    ais_error "and in the command:"
    ais_error "  AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON='reason ≥15 chars' git <cmd>"
    ais_error "Agents CANNOT authorize themselves. Ask the user or fix the gate."
    return 2
  fi

  # Opt-in ok, but missing auditable reason → ABORTS.
  if [ "${#reason}" -lt 15 ]; then
    ais_error "AI_STANDARDS_SKIP rejected for '$hook': missing AI_STANDARDS_SKIP_REASON"
    ais_error "(minimum 15 characters, describe why the bypass is needed)."
    return 2
  fi

  ais_warn "SKIP AUTHORIZED in '$hook' — reason: $reason"
  ais_warn "(AI_STANDARDS_ALLOW_SKIP active in standards.env; use only in emergencies.)"
  return 0
}

# Usage in hooks (respects set -e):
#   ais_handle_skip "pre-commit"   # exit 0 if skip ok; exit 1 if skip illegal; continues if not requested
ais_handle_skip() {
  local hook="${1:-hook}" rc
  set +e
  ais_skip "$hook"
  rc=$?
  set -e
  case "$rc" in
    0) exit 0 ;;   # authorized
    2) exit 1 ;;   # requested without authorization → fail git
    *) return 0 ;; # skip not requested → proceed with checks
  esac
}

# Chains the project's LOCAL hook, if it exists.
# Looks for, in this order: .husky/<name>, .git/hooks/<name>.local, scripts/hooks/<name>.
# Since the global core.hooksPath replaces .git/hooks, this preserves project hooks.
ais_chain_local() {
  local hook_name="$1"; shift
  local root; root="$(ais_repo_root)" || return 0
  local candidate
  for candidate in \
    "$root/.husky/$hook_name" \
    "$root/.git/hooks/$hook_name.local" \
    "$root/scripts/hooks/$hook_name"; do
    if [ -x "$candidate" ]; then
      ais_info "chaining local hook: ${candidate#"$root"/}"
      "$candidate" "$@" || return $?
      return 0
    fi
  done
  return 0
}

# True se um comando existe.
ais_has() { command -v "$1" >/dev/null 2>&1; }
