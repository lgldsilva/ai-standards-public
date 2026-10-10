#!/usr/bin/env bash
# common.sh — cache atômico, lock, HTTP injetável e helpers de credencial.
# shellcheck disable=SC2034  # globais USAGE_* consumidas por ai-usage
# Espera USAGE_ROOT (dir de ai-usage) e USAGE_SELF (caminho do ai-usage).
# Nunca grava/imprime token: credenciais só passam por stdin do curl (-H @-).

# "agora" é calculado UMA vez por processo (AI_USAGE_NOW em testes; senão printf %(%s)T do
# bash >= 4.2 sem fork; senão um único `date`). Subshells herdam o valor já calculado.
usage_init_now() {
  [ -n "${USAGE_NOW:-}" ] && return 0
  if [ -n "${AI_USAGE_NOW:-}" ]; then USAGE_NOW=$AI_USAGE_NOW
  else printf -v USAGE_NOW '%(%s)T' -1 2>/dev/null || USAGE_NOW=$(date +%s); fi
}
usage_now() { usage_init_now; printf '%s' "$USAGE_NOW"; }
usage_cache_dir() { printf '%s' "${AI_USAGE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/ai-standards/usage}"; }
usage_cache_path() { printf '%s/%s.json' "$(usage_cache_dir)" "$1"; }

# lowercase ASCII em bash puro (bash 3.2 não tem ${v,,}); resultado em USAGE_LC, sem fork.
usage_lc() {
  local s=$1 out="" c pre
  local U=ABCDEFGHIJKLMNOPQRSTUVWXYZ L=abcdefghijklmnopqrstuvwxyz
  case $s in *[A-Z]*) ;; *) USAGE_LC=$s; return 0 ;; esac
  while [ -n "$s" ]; do
    c=${s:0:1}; s=${s:1}
    case $U in *"$c"*) pre=${U%%"$c"*}; c=${L:${#pre}:1} ;; esac
    out="$out$c"
  done
  USAGE_LC=$out
}

# Conta/credencial: o provider pode definir `provider_account` (eco de tag curta e segura:
# pi, opencode, default...) = qual fonte de credencial SERÁ usada para o AI_USAGE_HARNESS atual.
# Chave do cache: <id>.json (tag vazia/default) ou <id>@<tag>.json. Define USAGE_KEY.
usage_load_provider() { # id → carrega providers/<id>.sh no shell atual (0 se existe)
  local pf
  unset -f provider_account provider_fetch provider_kind 2>/dev/null
  pf=$(usage_provider_file "$1" sh) || return 1
  # shellcheck disable=SC1090
  . "$pf"
}
usage_set_key() { # id
  local tag=""
  if declare -F provider_account >/dev/null 2>&1; then tag=$(provider_account 2>/dev/null); fi
  case "$tag" in ""|default|*[!a-z0-9_-]*) USAGE_KEY=$1 ;; *) USAGE_KEY="$1@$tag" ;; esac
  USAGE_CACHE_FILE="$(usage_cache_dir)/$USAGE_KEY.json"
}

# lê arquivo inteiro em USAGE_SLURP sem fork (vazio se ilegível)
usage_slurp() { USAGE_SLURP=""; [ -r "$1" ] && IFS= read -r -d '' USAGE_SLURP <"$1"; return 0; }
# usage_auth_obj FILE PROVIDER → 0 e USAGE_OBJ = corpo do objeto "PROVIDER":{...} (sem jq; objeto plano)
usage_auth_obj() {
  local re
  usage_slurp "$1"
  re='"'$2'"[[:space:]]*:[[:space:]]*\{([^}]*)\}'
  [[ $USAGE_SLURP =~ $re ]] || return 1
  USAGE_OBJ=${BASH_REMATCH[1]}
}
# usage_obj_has FIELD → 0 se USAGE_OBJ tem FIELD string não vazia
usage_obj_has() {
  local re='"'$1'"[[:space:]]*:[[:space:]]*"[^"]+"'
  [[ $USAGE_OBJ =~ $re ]]
}
# usage_exp_valid RAW → 0 se vazio/ilegível (deixa o servidor decidir) ou expira em > 60 s (s ou ms)
usage_exp_valid() {
  local e=$1
  case "$e" in ''|*[!0-9]*) return 0 ;; esac
  [ "$e" -gt 1000000000000 ] && e=$(( e / 1000 ))
  [ "$e" -gt $(( $(usage_now) + 60 )) ]
}
# usage_obj_expires_ok → USAGE_OBJ tem "expires": N válido (ou sem expires)
usage_obj_expires_ok() {
  local re='"expires"[[:space:]]*:[[:space:]]*"?([0-9]+)'
  if [[ $USAGE_OBJ =~ $re ]]; then usage_exp_valid "${BASH_REMATCH[1]}"; else return 0; fi
}
# usage_auth_has FILE PROVIDER FIELD → 0 se o objeto PROVIDER tem FIELD
usage_auth_has() { usage_auth_obj "$1" "$2" && usage_obj_has "$3"; }

# provider_account padrão p/ providers de API key (ordem: arquivo do harness → env → pi → opencode)
usage_key_account() { # provider-json-name ENVVAR...
  local prov=$1 v pi="$HOME/.pi/agent/auth.json" oc="$HOME/.local/share/opencode/auth.json"; shift
  case "${AI_USAGE_HARNESS:-}" in
    pi)       usage_auth_has "$pi" "$prov" key && { echo pi; return 0; } ;;
    opencode) usage_auth_has "$oc" "$prov" key && { echo opencode; return 0; } ;;
  esac
  for v in "$@"; do [ -n "${!v:-}" ] && { echo default; return 0; }; done
  if usage_auth_has "$pi" "$prov" key; then echo pi
  elif usage_auth_has "$oc" "$prov" key; then echo opencode
  else echo default; fi
}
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
  tmp=$(umask 077; mktemp "$d/.${id%%@*}.XXXXXX") || return 1
  if cat >"$tmp" && [ -s "$tmp" ]; then
    chmod 600 "$tmp"; mv -f "$tmp" "$d/$id.json"
  else
    rm -f "$tmp"; return 1
  fi
}

# --- lock (mkdir atômico; velho após 60 s; takeover race-safe via mv) ---
usage_lock_dir() { printf '%s/%s.lock' "$(usage_cache_dir)" "$1"; }

usage_lock_fresh() { usage_dir_fresh "$(usage_lock_dir "$1")"; }

# dir de lock vivo? epoch recente; sem epoch ainda (dono gravando) → mtime < 1 min
usage_dir_fresh() {
  local l=$1 e
  [ -d "$l" ] || return 1
  e=$(cat "$l/epoch" 2>/dev/null)
  case "$e" in
    ''|*[!0-9]*) [ -z "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] ;;
    *) [ $(( $(usage_now) - e )) -le 60 ] ;;
  esac
}

usage_lock_acquire() {
  local l g moved; l=$(usage_lock_dir "$1"); usage_ensure_dir
  mkdir "$l" 2>/dev/null && { usage_lock_stamp "$l"; return 0; }
  usage_dir_fresh "$l" && return 1
  # takeover do lock velho: só quem ganha o mutex mkdir ($l.take) mexe; re-checa sob o mutex,
  # renomeia para nome único (mv), apaga e só então faz mkdir (único vencedor segue).
  g="$l.take"
  if ! mkdir "$g" 2>/dev/null; then
    [ -n "$(find "$g" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$g" 2>/dev/null # mutex órfão
    return 1
  fi
  moved="$l.old.$$.$RANDOM"
  if [ -d "$l" ] && usage_dir_fresh "$l"; then rmdir "$g"; return 1; fi
  [ -d "$l" ] && mv "$l" "$moved" 2>/dev/null
  rm -rf "$moved"
  if mkdir "$l" 2>/dev/null; then usage_lock_stamp "$l"; rmdir "$g"; return 0; fi
  rmdir "$g"; return 1
}

usage_lock_stamp() { usage_now >"$1/epoch"; printf '%s' "$$" >"$1/pid"; }

usage_lock_release() { rm -rf "$(usage_lock_dir "$1")"; }

# --- refresh em background ---
# O PAI adquire o lock antes de disparar o filho e passa a posse (AI_USAGE_LOCK_HELD=1);
# o filho re-checa o frescor (AI_USAGE_BG=1) e libera o lock ao sair. Sem tempestade de spawns.
usage_spawn_refresh() { # key id
  [ "${AI_USAGE_NO_BG:-}" = 1 ] && return 0
  usage_lock_acquire "$1" || return 0
  if [ "${AI_USAGE_BG_SYNC:-}" = 1 ]; then
    AI_USAGE_LOCK_HELD=1 AI_USAGE_BG=1 "$USAGE_SELF" refresh "$2" >/dev/null 2>&1 </dev/null
    USAGE_REFRESHED=1
  else
    AI_USAGE_LOCK_HELD=1 AI_USAGE_BG=1 usage_detach "$USAGE_SELF" refresh "$2" >/dev/null 2>&1 </dev/null
  fi
  return 0
}

# Sessão própria para o refresh: alguns harnesses (ex.: Grok) matam o grupo de processos
# da statusline ao terminar; no mesmo grupo o filho morria com o lock na mão e o cache
# nunca atualizava. Double-fork síncrono: só retorna depois que o neto já está em outra
# sessão (sem corrida com o kill). perl (Linux e macOS) → setsid -f → nohup &.
usage_detach() {
  if [ -x /usr/bin/perl ]; then
    /usr/bin/perl -MPOSIX -e '
      my $p = fork; exit 1 unless defined $p;
      if ($p) { waitpid($p, 0); exit 0 }
      POSIX::setsid(); $SIG{HUP} = "IGNORE";
      my $q = fork; POSIX::_exit(0) if !defined $q || $q;
      exec @ARGV or POSIX::_exit(127);' "$@"
  elif command -v setsid >/dev/null 2>&1; then
    setsid -f "$@"
  else
    nohup "$@" &
  fi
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
