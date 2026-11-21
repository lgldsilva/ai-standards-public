#!/usr/bin/env bash
# _lib.sh — shared functions for ai-standards git hooks.
# NOT a hook; sourced by hooks (pre-commit, pre-push, commit-msg).

# Colors (disabled if not a TTY)
if [ -t 2 ]; then
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
  C_RED=''; C_YEL=''; C_GRN=''; C_DIM=''; C_RST=''
fi

# Per-run scratch directory. Fixed /tmp paths collide when two repos run the
# hooks at the same time: a coverage profile written by another module makes
# `go tool cover` fail with "cover: cannot run go list: exit status 2".
# Every temp artefact goes through ais_tmp so each hook run is isolated.
#
# Created here, at source time, on purpose: ais_tmp is called from command
# substitutions (subshells), where an assignment would be lost and an EXIT trap
# would delete the directory as soon as the substitution returned.
if [ -z "${AIS_TMPDIR:-}" ]; then
  if AIS_TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/ais.XXXXXXXX")"; then
    export AIS_TMPDIR
    trap 'rm -rf "${AIS_TMPDIR:?}"' EXIT
  else
    AIS_TMPDIR="${TMPDIR:-/tmp}"   # degraded: no isolation, but never rm -rf /tmp
    export AIS_TMPDIR
  fi
fi

ais_tmp() { printf '%s/%s' "$AIS_TMPDIR" "$1"; }

ais_info()  { printf '%s[ai-standards]%s %s\n'      "$C_DIM" "$C_RST" "$*" >&2; }
ais_warn()  { printf '%s[ai-standards]%s ⚠️  %s\n'  "$C_YEL" "$C_RST" "$*" >&2; }
ais_error() { printf '%s[ai-standards]%s ❌ %s\n'   "$C_RED" "$C_RST" "$*" >&2; }
ais_ok()    { printf '%s[ai-standards]%s ✅ %s\n'   "$C_GRN" "$C_RST" "$*" >&2; }

# Loads standards.env, if it exists (Sonar/depcheck/coverage/skip variables).
# AI_STANDARDS_HOME overrides the path (testing and custom installs).
# IMPORTANT: always returns 0 — under `set -e`, ending with a false test ([ -f ] && ...)
# would make the function return 1 and silently abort the hook.
# Loads the HUMAN-OWNED global config as data (ais_parse_kv, bypass keys
# accepted here only). Accepted line format: KEY=VALUE or KEY="VALUE" (plain
# assignments — NOT `export KEY=...`; export-prefixed lines are ignored with a
# warning, matching the data-not-code rule).
ais_load_env() {
  local home="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}"
  local cfg="$home/standards.env"
  if [ -f "$cfg" ]; then ais_parse_kv "$cfg" 1; fi
  return 0
}

# Parses a KEY=VALUE config file as DATA, never as code: no source, no command
# substitution, no backticks — a hostile committed file cannot execute anything.
# Only allowlisted keys are accepted (coverage scope, base branch); everything
# else is ignored with a warning. Bypass keys (ALLOW_SKIP / ALLOW_MAIN_PUSH /
# SKIP / SKIP_REASON) are read ONLY from the human-owned global standards.env;
# a repo file can never set them, and environment-inherited bypass values are
# zeroed before the human file is read so "it was exported somewhere upstream"
# never counts as opt-in.
ais_parse_kv() {
  local cfg="$1" allow_bypass="${2:-}"
  # Allowlisted DATA keys. Bypass keys are human-owned: accepted ONLY from the
  # global standards.env (allow_bypass=1, passed by ais_load_env) and never
  # from a committed repo file. Values still get the code-pattern rejection
  # below, so even the human file carries data, not code.
  # SONAR_TOKEN is human-owned like the bypass keys (it is a credential; a
  # committed repo file must never carry it) but is NOT a bypass: it only
  # flips the pre-push local-gate reminder from "not configured" to
  # "configured" (git-hooks/pre-push never runs sonar itself).
  # COVERAGE_MIN/AI_STANDARDS_BASE_BRANCH stay repo-overridable BY DESIGN — a
  # repo may lower its local floor (CI still enforces the canonical one).
  # Documented intent, not an oversight.
  local allowed=' COVER_PKGS COVERAGE_PKGS COVERAGE_MIN COVERAGE_EXCLUDE AI_STANDARDS_BASE_BRANCH SONAR_HOST_URL SONAR_PROJECT_KEY DEPCHECK_FAIL_CVSS '
  local line key value
  # NOTE: bypass-key matching is a hardcoded case pattern below (add a key
  # THERE, not here); bypass keys are also accepted only when allow_bypass=1.
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in ''|\#*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    key="${line%%=*}"; value="${line#*=}"
    # Trim leading whitespace from the value too ('KEY = value' form leaves a
    # leading space); trailing quotes are stripped below.
    value="${value#"${value%%[![:space:]]*}"}"
    # Normalize the key BEFORE any dispatch (regex-branch matching and the
    # allowlist below compare the trimmed key; 'KEY = value' must work).
    # Trim leading/trailing whitespace only — internal spaces stay (a key like
    # 'COV ERAGE_MIN' is then NOT a valid key and falls to the not-allowlisted
    # branch; that is the fail-safe direction).
    key="${key#"${key%%[![:space:]]*}"}"     # ltrim
    key="${key%"${key##*[![:space:]]}"}"     # rtrim
    # Strip optional surrounding quotes FIRST (KEY="value" / KEY='value') —
    # otherwise the code-pattern rejection below would discard every quoted
    # value as 'suspicious' (caught by the usage lane, OSS review follow-up).
    case "$value" in
      \"*\") value="${value#\"}"; value="${value%\"}" ;;
      \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    # Reject anything that looks like code or expansion, even in values —
    # EXCEPT for the regex-pattern keys (COVERAGE_EXCLUDE / COVERAGE_PKGS /
    # COVER_PKGS), where parens, pipes, braces and backslash are legitimate
    # Go-pattern syntax (e.g. 'pkg/(gen|tmp)/.*', 'foo\.bar', 'a{2,3}').
    # For those, only expansion and command separators stay forbidden. Fails
    # safe: a dropped value makes the gate stricter, never looser.
    case "$key" in
      COVER_PKGS|COVERAGE_PKGS|COVERAGE_EXCLUDE)
        case "$value" in
          *'$'*|*'`'*|*';'*|*'&'*|*"'"*|*'"'*)
            ais_warn "config: ignoring suspicious line in $cfg: ${line%%=*}=..."
            continue ;;
        esac ;;
      *)
        case "$key$value" in
          *'$'*|*'`'*|*';'*|*'&'*|*"|"*|*'('*|*')'*|*'{'*|*'}'*|*"'"*|*'"'*|*'\\'*)
            ais_warn "config: ignoring suspicious line in $cfg: ${line%%=*}=..."
            continue ;;
        esac ;;
    esac
    case "$key" in
      AI_STANDARDS_ALLOW_SKIP|AI_STANDARDS_SKIP|AI_STANDARDS_SKIP_REASON|AIS_ALLOW_MAIN_PUSH)
        if [ "$allow_bypass" = 1 ]; then
          case "$key" in
            AI_STANDARDS_ALLOW_SKIP) export AI_STANDARDS_ALLOW_SKIP="$value" ;;
            AI_STANDARDS_SKIP) export AI_STANDARDS_SKIP="$value" ;;
            AI_STANDARDS_SKIP_REASON) export AI_STANDARDS_SKIP_REASON="$value" ;;
            AIS_ALLOW_MAIN_PUSH) export AIS_ALLOW_MAIN_PUSH="$value" ;;
          esac
          continue
        fi
        ais_warn "config: bypass key $key ignored from $cfg (human-owned standards.env only)"
        continue ;;
      SONAR_TOKEN)
        # Credential, human-owned: global standards.env only, never a repo file.
        if [ "$allow_bypass" = 1 ]; then export SONAR_TOKEN="$value"; continue; fi
        ais_warn "config: SONAR_TOKEN ignored from $cfg (human-owned standards.env only)"
        continue ;;
    esac
    case "$allowed" in
      *" $key "*)
        # Quotes were already stripped unconditionally above.
        ais_set_kv "$key" "$value"
        ;;
      *)
        ais_warn "config: key $key not allowlisted — ignored (see git-hooks/_lib.sh ais_parse_kv)"
        ;;
    esac
  done < "$cfg"
  return 0
}

# Publishes one allowlisted KEY=VALUE pair as a hook variable. Called by
# ais_parse_kv with a validated key. Kept as an explicit case (not a dynamic
# printf -v) so the set of accepted keys stays visible in one place.
# shellcheck disable=SC2034  # coverage/config values consumed by the hooks' gate logic (floors, sonar reminder, base branch)
ais_set_kv() {
  local key="$1" value="$2"
  case "$key" in
    COVER_PKGS) COVER_PKGS="$value" ;;
    COVERAGE_PKGS) COVERAGE_PKGS="$value" ;;
    COVERAGE_MIN) COVERAGE_MIN="$value" ;;
    COVERAGE_EXCLUDE) COVERAGE_EXCLUDE="$value" ;;
    AI_STANDARDS_BASE_BRANCH) AI_STANDARDS_BASE_BRANCH="$value" ;;
    SONAR_HOST_URL) SONAR_HOST_URL="$value" ;;
    SONAR_PROJECT_KEY) SONAR_PROJECT_KEY="$value" ;;
    DEPCHECK_FAIL_CVSS) DEPCHECK_FAIL_CVSS="$value" ;;
  esac
}

# Zeroes environment-inherited bypass controls. The ONLY source of a bypass is
# the human-owned global standards.env, read right after this call.
ais_zero_bypass_env() {
  # Only the two HUMAN-OWNED authorization knobs are cleared from the inherited
  # environment. SKIP/SKIP_REASON describe the request on the git command itself
  # (set by the caller, e.g. a human-typed emergency command) and must survive;
  # without them a legitimately authorized human bypass would break.
  unset AI_STANDARDS_ALLOW_SKIP AIS_ALLOW_MAIN_PUSH
}

# Loads optional per-repo overrides from <repo>/.ai-standards.env (committed).
# Call after the worktree root is known. Overrides global standards.env for
# coverage scope (COVER_PKGS / COVERAGE_PKGS / COVERAGE_MIN / COVERAGE_EXCLUDE).
#
# Security: the repo file is parsed as DATA (ais_parse_kv, allowlisted keys
# only) — never sourced — and cannot set bypass keys at all.
ais_load_repo_env() {
  local root="${1:-}"
  if [ -z "$root" ]; then
    root="$(ais_repo_root 2>/dev/null)" || return 0
  fi
  local cfg="$root/.ai-standards.env"
  if [ ! -f "$cfg" ]; then
    return 0
  fi
  ais_parse_kv "$cfg"
  ais_info "repo config (data-only parse): $cfg"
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
# Priority order (deliberate, since the trust-gating refactor):
#   1. .git/hooks/<name>.local — user-authored, untracked, trusted by construction
#   2. .husky/<name>, scripts/hooks/<name> — repo-tracked, require ais.trusted=true
# (Previously .husky won over .local; .local-first preserves the user's
# out-of-band override even when a repo ships its own husky hook.)
# Since the global core.hooksPath replaces .git/hooks, this preserves project hooks.
#
# Security: hooks found in the CHECKOUT (.husky/, scripts/hooks/) are code from
# the repo — a public clone must never execute them implicitly. They run only
# after an explicit per-repo trust: `git config ais.trusted true` (like
# direnv allow). `.git/hooks/<name>.local` (not tracked, written by the user)
# always runs.
ais_chain_local() {
  local hook_name="$1"; shift
  local root; root="$(ais_repo_root)" || return 0
  local candidate
  # .local hook: user-authored, untracked — trusted by construction.
  if [ -x "$root/.git/hooks/$hook_name.local" ]; then
    ais_info "chaining local hook: .git/hooks/$hook_name.local"
    if [ "${AIS_STDIN_DATA-}" ]; then printf '%s\n' "$AIS_STDIN_DATA" | "$root/.git/hooks/$hook_name.local" "$@"; else "$root/.git/hooks/$hook_name.local" "$@"; fi
    return $?
  fi
  # Repo-tracked hooks: require EXPLICIT trust (git config --bool accepts
  # yes/1/on as true — any boolean-true value authorizes; an explicit false
  # stays blocked). Don't gate on exit code alone, which is 0 for any set value.
  if [ "$(git -C "$root" config --bool ais.trusted 2>/dev/null)" != "true" ]; then
    return 0
  fi
  for candidate in \
    "$root/.husky/$hook_name" \
    "$root/scripts/hooks/$hook_name"; do
    if [ -x "$candidate" ]; then
      ais_info "chaining trusted repo hook: ${candidate#"$root"/}"
      if [ "${AIS_STDIN_DATA-}" ]; then printf '%s\n' "$AIS_STDIN_DATA" | "$candidate" "$@"; else "$candidate" "$@"; fi
      return $?
    fi
  done
  return 0
}

# True se um comando existe.
ais_has() { command -v "$1" >/dev/null 2>&1; }

# Fast per-stack lint for pre-commit (core/60 §"Where the gates run": pre-commit = ✅).
# Scoped to STAGED files; degrades with ais_warn when a tool is missing — it NEVER
# blocks solely because a linter is absent (CI is the definitive barrier).
# Returns 1 if a PRESENT, configured check finds issues (caller fails the commit).
ais_fast_lint() {
  local staged gofiles bad lf=0
  staged="$(git diff --cached --name-only --diff-filter=ACM 2>/dev/null || true)"
  if [ -z "$staged" ]; then
    ais_ok "no staged files — lint skipped."
    return 0
  fi

  # --- Go: gofmt on staged .go files (universal, config-free, fast) ---
  if printf '%s\n' "$staged" | grep -q '\.go$'; then
    if ais_has gofmt; then
      gofiles="$(printf '%s\n' "$staged" | grep '\.go$' | tr '\n' ' ')"
      # shellcheck disable=SC2086
      bad="$(gofmt -l $gofiles 2>/dev/null || true)"
      if [ -n "$bad" ]; then
        ais_error "gofmt would reformat (run 'gofmt -w' on these):"
        printf '%s\n' "$bad" | sed 's/^/    /' >&2
        lf=1
      else ais_ok "gofmt — staged Go OK."; fi
    else ais_warn "gofmt missing — skipping Go format check."; fi
  fi

  # --- Node: the project's OWN 'lint' script, if defined in package.json ---
  if [ -f package.json ] && ais_has npm && printf '%s\n' "$staged" | grep -qE '\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte)$|^package\.json$'; then
    if grep -q '"lint"' package.json 2>/dev/null; then
      if npm run lint --silent >"$(ais_tmp npm_lint.log)" 2>&1; then
        ais_ok "npm run lint — OK."
      else
        ais_error "npm run lint failed:"; sed 's/^/    /' "$(ais_tmp npm_lint.log)" >&2; lf=1
      fi
    else ais_warn "package.json has no 'lint' script — skipping JS lint."; fi
  fi

  # --- Python: ruff (fast, auto-config) or flake8 (only if configured) ---
  if printf '%s\n' "$staged" | grep -q '\.py$'; then
    if ais_has ruff; then
      if ruff check . >"$(ais_tmp ruff.log)" 2>&1; then ais_ok "ruff check — OK."
      else ais_error "ruff found issues:"; sed 's/^/    /' "$(ais_tmp ruff.log)" >&2; lf=1; fi
    elif ais_has flake8 && { [ -f .flake8 ] || [ -f setup.cfg ] || [ -f pyproject.toml ] || [ -f tox.ini ]; }; then
      if flake8 . >"$(ais_tmp flake8.log)" 2>&1; then ais_ok "flake8 — OK."
      else ais_error "flake8 found issues:"; sed 's/^/    /' "$(ais_tmp flake8.log)" >&2; lf=1; fi
    else ais_warn "no Python linter (ruff/flake8) — skipping Python lint."; fi
  fi

  # --- Secrets (all stacks): gitleaks on staged changes, if available ---
  # gitleaks v8 dropped `protect`; probe once so an unsupported CLI degrades.
  if ais_has gitleaks; then
    if gitleaks protect --help >/dev/null 2>&1; then
      if gitleaks protect --staged --redact --verbose >"$(ais_tmp gitleaks.log)" 2>&1; then
        ais_ok "gitleaks — staged OK."
      else
        ais_error "gitleaks found secrets in staged changes:"; sed 's/^/    /' "$(ais_tmp gitleaks.log)" >&2; lf=1
      fi
    else
      ais_warn "gitleaks 'protect' unsupported (v8+) — run 'gitleaks detect' in CI."
    fi
  else ais_warn "gitleaks missing — skipping staged secret scan."; fi

  return "$lf"
}

# Go static checks for pre-push (core/60: Go correctness + optional dep vuln scan).
#   - go vet ./...      : BLOCKS on findings. go test already runs vet's default
#     analyzers, so this is an explicit, separately-reported gate and a guardrail
#     against a future 'go test -vet=off'.
#   - govulncheck ./... : dependency vuln scan; NON-blocking (warns on findings —
#     CI is the barrier, mirroring core/60's depcheck row). Degrades when absent.
# Returns 1 only on go vet failures; govulncheck never fails the push.
ais_go_static_checks() {
  local rc=0
  if ais_has go; then
    ais_info "→ go vet ./..."
    if go vet ./... >"$(ais_tmp govet.log)" 2>&1; then
      ais_ok "go vet — OK."
    else
      ais_error "go vet found issues:"; sed 's/^/    /' "$(ais_tmp govet.log)" >&2; rc=1
    fi
  fi
  if ais_has govulncheck; then
    ais_info "→ govulncheck ./..."
    if govulncheck ./... >"$(ais_tmp govuln.log)" 2>&1; then
      ais_ok "govulncheck — no known vulnerabilities."
    else
      ais_warn "govulncheck reported findings (review; CI is the blocking barrier):"
      sed 's/^/    /' "$(ais_tmp govuln.log)" >&2
    fi
  else
    ais_warn "govulncheck missing — skipping Go dependency vuln scan (CI is the barrier)."
  fi
  return "$rc"
}
