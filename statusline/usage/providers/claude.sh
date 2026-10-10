#!/usr/bin/env bash
# claude.sh — cota de assinatura Claude (OAuth) para o ai-usage (provider "claude").
# Usado quando modelos Claude rodam fora do Claude Code (pi, opencode).
# Endpoint NÃO documentado: GET https://api.anthropic.com/api/oauth/usage
# Só LÊ credenciais: nunca faz refresh/rotação e nunca escreve em arquivo de credencial
# (o Claude Code é dono do arquivo). Token só vai por stdin do usage_http (headers):
# nunca argv, log ou cache. Token expirado → exit 3 (nocred).

CLAUDE_USAGE_URL="https://api.anthropic.com/api/oauth/usage"

provider_kind() { echo windows; }

# JSON de credencial do Claude Code: arquivo; no macOS, Keychain quando o arquivo não existe.
claude_raw_creds() {
  local f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.credentials.json"
  if [ -e "$f" ]; then
    cat "$f" 2>/dev/null
  elif command -v security >/dev/null 2>&1; then
    security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null
  fi
  return 0
}

# claude_oauth_token RAW KIND → imprime accessToken se existir e não tiver expirado.
# KIND=claude: .claudeAiOauth.{accessToken,expiresAt}; KIND=pi: .anthropic (type oauth).
# expiresAt pode ser ms ou s. Expiração ausente/ilegível: deixa o servidor decidir.
claude_oauth_token() {
  local raw=$1 kind=$2 tok exp
  if [ "$kind" = pi ]; then
    tok=$(printf '%s' "$raw" | jq -r '.anthropic | select(type == "object" and .type == "oauth") | .access // empty' 2>/dev/null)
    exp=$(printf '%s' "$raw" | jq -r '.anthropic | select(type == "object") | .expires // empty' 2>/dev/null)
  else
    tok=$(printf '%s' "$raw" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
    exp=$(printf '%s' "$raw" | jq -r '.claudeAiOauth.expiresAt // empty' 2>/dev/null)
  fi
  [ -n "$tok" ] || return 1
  usage_exp_valid "$exp" || return 1   # expira em < 60 s conta como expirado
  printf '%s' "$tok"
}

# claude_candidate FILE KIND → token de um arquivo (vazio se ausente/ilegível/expirado)
claude_candidate() {
  local raw
  [ -r "$1" ] || return 0
  raw=$(cat "$1" 2>/dev/null) || return 0
  claude_oauth_token "$raw" "$2" || return 0
}

# Ordem: pi (só com harness pi: ~/.pi/agent/auth.json) → credencial do Claude Code.
claude_pick_token() {
  local tok=""
  if [ "$(usage_harness)" = pi ]; then
    tok=$(claude_candidate "$HOME/.pi/agent/auth.json" pi)
  fi
  if [ -z "$tok" ]; then
    tok=$(claude_oauth_token "$(claude_raw_creds)" claude)
  fi
  [ -n "$tok" ] || return 1
  printf '%s' "$tok"
}

# Fonte de credencial que será usada (mesma ordem do claude_pick_token), sem jq/rede.
provider_account() {
  if [ "${AI_USAGE_HARNESS:-}" = pi ] && usage_auth_obj "$HOME/.pi/agent/auth.json" anthropic \
     && usage_obj_has access && [[ $USAGE_OBJ =~ \"type\"[[:space:]]*:[[:space:]]*\"oauth\" ]] \
     && usage_obj_expires_ok; then
    echo pi
  else
    echo default
  fi
}

provider_fetch() {
  local tok
  tok=$(claude_pick_token) || return 3
  printf 'Authorization: Bearer %s\nanthropic-beta: oauth-2025-04-20\nContent-Type: application/json\n' "$tok" \
    | usage_http "$CLAUDE_USAGE_URL"
}
