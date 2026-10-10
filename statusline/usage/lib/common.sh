#!/usr/bin/env bash
# common.sh — cache atômico, lock, HTTP injetável e helpers de credencial.
# Espera USAGE_ROOT (dir de ai-usage) e USAGE_SELF (caminho do ai-usage).
# Nunca grava/imprime token: credenciais só passam por stdin do curl (-H @-).

usage_now() { printf '%s' "${AI_USAGE_NOW:-$(date +%s)}"; }
usage_cache_dir() { printf '%s' "${AI_USAGE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/ai-standards/usage}"; }
usage_cache_path() { printf '%s/%s.json' "$(usage_cache_dir)" "$1"; }
usage_valid_id() { case "$1" in ""|*[!a-z0-9_-]*) return 1 ;; esac; return 0; }

usage_ensure_dir() {
  local d; d=$(usage_cache_dir)
  [ -d "$d" ] || (umask 077; mkdir -p "$d")
  chmod 700 "$d" 2>/dev/null || true
}

# TTLs (s): janelas 120, saldo 300, erro/nocred 300
usage_ttl() {
  case "$1" in
    windows) printf '%s' "${AI_USAGE_TTL_WINDOWS:-120}" ;;
    balance) printf '%s' "${AI_USAGE_TTL_BALANCE:-300}" ;;
    *)       printf '%s' "${AI_USAGE_TTL_ERROR:-300}" ;;
  esac
}

# providers: AI_USAGE_PROVIDERS_DIR (extra, vem primeiro; STRICT=1 só ele) e $USAGE_ROOT/providers
usage_provider_file() { # id ext → caminho
  local d
  for d in "${AI_USAGE_PROVIDERS_DIR:-}" "$([ "${AI_USAGE_PROVIDERS_STRICT:-}" = 1 ] || printf '%s' "$USAGE_ROOT/providers")"; do
    [ -n "$d" ] && [ -f "$d/$1.$2" ] && { printf '%s' "$d/$1.$2"; return 0; }
  done
  return 1
}

# stdin → cache/<id>.json (tmp + mv, 0600)
usage_cache_write() {
  local id=$1 d tmp
  usage_ensure_dir; d=$(usage_cache_dir)
  tmp=$(umask 077; mktemp "$d/.$id.XXXXXX") || return 1
  if cat >"$tmp" && [ -s "$tmp" ]; then
    chmod 600 "$tmp"; mv -f "$tmp" "$d/$id.json"
  else
    rm -f "$tmp"; return 1
  fi
}

# --- lock (mkdir atômico; velho após 60 s) ---
usage_lock_dir() { printf '%s/%s.lock' "$(usage_cache_dir)" "$1"; }

usage_lock_fresh() {
  local l e; l=$(usage_lock_dir "$1")
  [ -d "$l" ] || return 1
  e=$(cat "$l/epoch" 2>/dev/null)
  case "$e" in
    ''|*[!0-9]*) # dono ainda gravando (ou morreu antes): usa mtime
      [ -z "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] ;;
    *) [ $(( $(usage_now) - e )) -le 60 ] ;;
  esac
}

usage_lock_acquire() {
  local l; l=$(usage_lock_dir "$1"); usage_ensure_dir
  if ! mkdir "$l" 2>/dev/null; then
    usage_lock_fresh "$1" && return 1
    rm -rf "$l"; mkdir "$l" 2>/dev/null || return 1
  fi
  usage_now >"$l/epoch"; printf '%s' "$$" >"$l/pid"
  return 0
}

usage_lock_release() { rm -rf "$(usage_lock_dir "$1")"; }

# --- frescor ---
# 0 (stale) se cache ausente/inválido/vencido; 1 se fresco.
usage_is_stale() {
  local f info fa ok nw hb ttl tb age
  f=$(usage_cache_path "$1"); [ -s "$f" ] || return 0
  info=$(jq -r '[(.fetched_at // 0 | floor), (.ok | tostring), ((.windows // []) | length), (.balance != null)] | map(tostring) | join(" ")' "$f" 2>/dev/null) || return 0
  read -r fa ok nw hb <<<"$info"
  [ -n "$fa" ] || return 0
  if [ "$ok" != true ]; then ttl=$(usage_ttl error)
  else
    ttl=""
    [ "${nw:-0}" -gt 0 ] && ttl=$(usage_ttl windows)
    if [ "$hb" = true ]; then
      tb=$(usage_ttl balance)
      if [ -z "$ttl" ] || [ "$tb" -lt "$ttl" ]; then ttl=$tb; fi
    fi
    [ -n "$ttl" ] || ttl=$(usage_ttl balance)
  fi
  age=$(( $(usage_now) - fa ))
  [ "$age" -ge "$ttl" ]
}

# --- refresh em background ---
usage_spawn_refresh() {
  [ "${AI_USAGE_NO_BG:-}" = 1 ] && return 0
  if [ "${AI_USAGE_BG_SYNC:-}" = 1 ]; then
    "$USAGE_SELF" refresh "$1" >/dev/null 2>&1 </dev/null
  else
    (nohup "$USAGE_SELF" refresh "$1" >/dev/null 2>&1 </dev/null &)
  fi
  return 0
}

usage_maybe_refresh() {
  usage_is_stale "$1" || return 0
  usage_lock_fresh "$1" && return 0
  usage_spawn_refresh "$1"
}

# --- helpers para providers ---
# Headers (um por linha) chegam por stdin; o corpo vai para stdout.
usage_http() {
  local url=$1; shift
  if [ -n "${AI_USAGE_HTTP:-}" ]; then
    "$AI_USAGE_HTTP" "$url" "$@"
  else
    curl -fsS --max-time "${AI_USAGE_HTTP_TIMEOUT:-5}" -H @- "$@" "$url"
  fi
}

usage_cred_env() { # VAR... → primeiro valor não vazio
  local v
  for v in "$@"; do
    if [ -n "${!v:-}" ]; then printf '%s' "${!v}"; return 0; fi
  done
  return 0
}

usage_cred_json() { # FILE JQ_EXPR → valor (vazio se ausente)
  [ -r "$1" ] || return 0
  jq -r "($2) // empty" "$1" 2>/dev/null || true
}

usage_harness() { printf '%s' "${AI_USAGE_HARNESS:-}"; }
