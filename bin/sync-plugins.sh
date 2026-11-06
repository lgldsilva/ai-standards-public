#!/usr/bin/env bash
# sync-plugins.sh — installs the Claude Code marketplaces and plugins listed
# in setup/manifest that this machine lacks. What is already installed is
# never removed nor re-toggled: local choices win; the manifest's
# enabled/disabled state applies only on first install.
#   --check     reports what is missing (exit 1 when something is)
#   --dry-run   shows what would be installed
# AIS_SYNC_PLUGINS=0 skips it (tests, offline machines). Network failures
# warn and do not fail the sync: the next run tries again.
set -uo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
# shellcheck source=bin/manifest-lib.sh
. "$AIS_HOME/bin/manifest-lib.sh"

MODE="apply"; [ "${1:-}" = "--check" ] && MODE="check"; [ "${1:-}" = "--dry-run" ] && MODE="dry"
DRIFT=0
c_g=$'\033[32m'; c_y=$'\033[33m'; c_d=$'\033[2m'; c_r=$'\033[0m'; [ -t 1 ] || { c_g=''; c_y=''; c_d=''; c_r=''; }
ok()   { printf '  %s✓%s %s\n' "$c_g" "$c_r" "$*"; }
skip() { printf '  %s·%s %s\n' "$c_d" "$c_r" "$*"; }
chg()  { printf '  %s~%s %s\n' "$c_y" "$c_r" "$*"; DRIFT=1; }
warn() { printf '  %s!%s %s\n' "$c_y" "$c_r" "$*"; }

has_line() { printf '%s\n' "$2" | grep -qxF "$1"; } # $1=needle $2=lines

sync_marketplaces() { # $1=names already known
  local _k _h name src
  while read -r _k _h name src; do
    [ "$_h" = claude ] || continue
    if has_line "$name" "$1"; then ok "plugins: marketplace $name"; continue; fi
    case "$MODE" in
      check) chg "plugins: marketplace $name missing" ;;
      dry) chg "plugins (dry-run): would add marketplace $name ($src)" ;;
      *) if claude plugin marketplace add "$src" >/dev/null 2>&1; then chg "plugins: marketplace $name added"
         else warn "plugins: could not add marketplace $name ($src) — offline? next sync retries"; fi ;;
    esac
  done < <(manifest_records marketplace)
}

install_plugin() { # $1=id $2=enabled|disabled
  claude plugin install "$1" --scope user >/dev/null 2>&1 || return 1
  case "$2" in
    disabled) claude plugin disable "$1" --scope user >/dev/null 2>&1 || return 1 ;;
    *) claude plugin enable "$1" --scope user >/dev/null 2>&1 || true ;;
  esac
}

sync_plugin_list() { # $1=ids already installed
  local _k _h id state
  while read -r _k _h id state; do
    [ "$_h" = claude ] || continue
    if has_line "$id" "$1"; then ok "plugins: $id"; continue; fi
    case "$MODE" in
      check) chg "plugins: $id missing" ;;
      dry) chg "plugins (dry-run): would install $id (${state:-enabled})" ;;
      *) if install_plugin "$id" "${state:-enabled}"; then chg "plugins: $id installed (${state:-enabled})"
         else warn "plugins: could not install $id — offline? next sync retries"; fi ;;
    esac
  done < <(manifest_records plugin)
}

main() {
  [ "${AIS_SYNC_PLUGINS:-1}" != 0 ] || { skip "plugins: AIS_SYNC_PLUGINS=0"; return 0; }
  command -v claude >/dev/null 2>&1 || { skip "plugins: claude not installed"; return 0; }
  local known installed
  known=$(claude plugin marketplace list --json 2>/dev/null | json_field name) \
    || { warn "plugins: needs jq or python3 to read 'claude plugin … --json'"; return 0; }
  sync_marketplaces "$known"
  installed=$(claude plugin list --json 2>/dev/null | json_field id) || installed=""
  sync_plugin_list "$installed"
  [ "$MODE" != check ] || [ "$DRIFT" -eq 0 ] || return 1
  return 0
}
main
