#!/usr/bin/env bash
# Provider cursor — plano do Cursor (ciclo mensal). Kind: windows.
# Credencial (nunca impressa/gravada), nesta ordem:
#   1. ~/.config/cursor/auth.json (cursor-agent) → accessToken
#   2. state.vscdb → ItemTable "cursorAuth/accessToken" (só se sqlite3 existir)
# JWT sem exp futuro ou sem sub → exit 3 (nocred). Cookie como o CodexBar:
#   WorkosCursorSessionToken=<sub após o último "|">%3A%3A<accessToken>
# O cookie só segue por stdin (usage_http → curl -H @-).

provider_kind() { echo windows; }

# payload do JWT (base64url → base64 com padding; base64 -d no Linux, -D no macOS)
cursor_jwt_payload() {
  local p dec m
  p=$(printf '%s' "$1" | cut -d. -f2 | tr '_-' '/+')
  m=$(( ${#p} % 4 ))
  case $m in 2) p="$p==" ;; 3) p="$p=" ;; esac
  dec=$(printf '%s' "$p" | base64 -d 2>/dev/null) || dec=$(printf '%s' "$p" | base64 -D 2>/dev/null) || return 1
  printf '%s' "$dec"
}

# token → uid (se o JWT ainda não expirou e o uid é seguro); senão vazio
cursor_uid() {
  local claims uid
  claims=$(cursor_jwt_payload "$1") || return 0
  uid=$(printf '%s' "$claims" | jq -r --argjson now "$(usage_now)" \
    'if (type == "object") and ((.exp // 0) > ($now + 60)) and ((.sub // "") != "")
     then (.sub | split("|") | last) else empty end' 2>/dev/null)
  case "$uid" in ""|*[!A-Za-z0-9._-]*) return 0 ;; esac
  printf '%s' "$uid"
}

# define CUR_UID e CUR_TOK com o primeiro token válido
cursor_try_token() {
  [ -n "$1" ] || return 1
  CUR_UID=$(cursor_uid "$1")
  [ -n "$CUR_UID" ] || return 1
  CUR_TOK=$1
}

cursor_session() {
  local cfg db t
  cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
  t=$(usage_cred_json "$cfg/cursor/auth.json" '.accessToken')
  cursor_try_token "$t" && return 0
  command -v sqlite3 >/dev/null 2>&1 || return 1
  for db in "$cfg/Cursor/User/globalStorage/state.vscdb" \
            "$HOME/Library/Application Support/Cursor/User/globalStorage/state.vscdb"; do
    [ -f "$db" ] || continue
    t=$(sqlite3 -readonly "$db" "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken' LIMIT 1;" 2>/dev/null)
    cursor_try_token "$t" && return 0
  done
  return 1
}

# cursor-agent (auth.json) = default; sem ele, o app (state.vscdb) = "app".
provider_account() {
  local db re='"accessToken"[[:space:]]*:[[:space:]]*"[^"]+"'
  usage_slurp "${XDG_CONFIG_HOME:-$HOME/.config}/cursor/auth.json"
  if [[ $USAGE_SLURP =~ $re ]]; then echo default; return 0; fi
  for db in "${XDG_CONFIG_HOME:-$HOME/.config}/Cursor/User/globalStorage/state.vscdb" \
            "$HOME/Library/Application Support/Cursor/User/globalStorage/state.vscdb"; do
    [ -f "$db" ] && { echo app; return 0; }
  done
  echo default
}

provider_fetch() {
  local CUR_UID="" CUR_TOK="" ck rc
  cursor_session || return 3
  ck="${CUR_UID}%3A%3A${CUR_TOK}"
  # valida a sessão: HTTP 401/403 vira rc 22 (curl -f) → credencial recusada
  printf 'Cookie: WorkosCursorSessionToken=%s\n' "$ck" \
    | usage_http "https://cursor.com/api/auth/me" -H 'Accept: application/json' >/dev/null
  rc=$?
  [ "$rc" -eq 22 ] && return 3
  [ "$rc" -eq 0 ] || return 1
  printf 'Cookie: WorkosCursorSessionToken=%s\n' "$ck" \
    | usage_http "https://cursor.com/api/usage-summary" -H 'Accept: application/json'
}
