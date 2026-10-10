#!/usr/bin/env bash
# copilot.sh — GitHub Copilot: cota de premium requests (mensal). Endpoint NÃO documentado:
#   GET https://api.github.com/copilot_internal/user
# Credenciais, na ordem (vence a primeira que responde 200; cada uma tenta "token" e "Bearer"):
#   1. CLI do Copilot: ~/.copilot/config.json → authTokens.*.token (JSONC: linhas // ignoradas)
#   2. ~/.config/github-copilot/apps.json → .*.oauth_token
#   3. harness pi:       ~/.pi/agent/auth.json → ["github-copilot"].refresh (token OAuth gho_/ghu_)
#   4. harness opencode: ~/.local/share/opencode/auth.json → ["github-copilot"].refresh
#   5. env GH_TOKEN / GITHUB_TOKEN
#   6. gh auth token (se gh existir; tokens do gh podem não ter escopo copilot → 404/403)
# Token só trafega por stdin do curl (headers); nunca em argv, stdout de log ou cache.
# Sem credencial → exit 3 (nocred). Credencial(is) presente(s) mas rejeitada(s) → exit 1 (http).

COPILOT_URL="https://api.github.com/copilot_internal/user"

provider_kind() { echo windows; }

# copilot_token FONTE → token (vazio se a fonte não existe ou não se aplica ao harness)
copilot_token() {
  case "$1" in
    cli)
      sed '/^[[:space:]]*\/\//d' "$HOME/.copilot/config.json" 2>/dev/null \
        | jq -r '[.authTokens // {} | .[]? | .token // empty] | .[0] // empty' 2>/dev/null ;;
    apps)
      usage_cred_json "$HOME/.config/github-copilot/apps.json" '[.[]? | .oauth_token // empty] | .[0]' ;;
    pi)
      [ "$(usage_harness)" = pi ] || return 0
      usage_cred_json "$HOME/.pi/agent/auth.json" '.["github-copilot"].refresh' ;;
    opencode)
      [ "$(usage_harness)" = opencode ] || return 0
      usage_cred_json "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json" '.["github-copilot"].refresh' ;;
    env)
      usage_cred_env GH_TOKEN GITHUB_TOKEN ;;
    gh)
      command -v gh >/dev/null 2>&1 && gh auth token 2>/dev/null ;;
  esac
  return 0
}

# Primeira fonte que existe (mesma ordem de provider_fetch): cli/apps/env/gh = default.
provider_account() {
  local re='"(token|oauth_token)"[[:space:]]*:[[:space:]]*"[^"]+"'
  usage_slurp "$HOME/.copilot/config.json"; [[ $USAGE_SLURP =~ $re ]] && { echo default; return 0; }
  usage_slurp "$HOME/.config/github-copilot/apps.json"; [[ $USAGE_SLURP =~ $re ]] && { echo default; return 0; }
  if [ "${AI_USAGE_HARNESS:-}" = pi ] && usage_auth_has "$HOME/.pi/agent/auth.json" github-copilot refresh; then
    echo pi; return 0
  fi
  if [ "${AI_USAGE_HARNESS:-}" = opencode ] \
     && usage_auth_has "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json" github-copilot refresh; then
    echo opencode; return 0
  fi
  echo default
}

# copilot_get ESQUEMA TOKEN → corpo em stdout (headers só via stdin)
copilot_get() {
  {
    printf 'Authorization: %s %s\n' "$1" "$2"
    printf 'Accept: application/json\n'
    printf 'X-GitHub-Api-Version: 2025-04-01\n'
    printf 'User-Agent: ai-standards-statusline\n'
  } | usage_http "$COPILOT_URL"
}

provider_fetch() {
  local src tok scheme body tried=0
  for src in cli apps pi opencode env gh; do
    tok=$(copilot_token "$src")
    [ -n "$tok" ] || continue
    tried=1
    for scheme in token Bearer; do
      body=$(copilot_get "$scheme" "$tok") && [ -n "$body" ] && { printf '%s' "$body"; return 0; }
    done
  done
  [ "$tried" -eq 1 ] && return 1
  return 3
}
