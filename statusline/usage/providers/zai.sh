#!/usr/bin/env bash
# zai — Z.ai GLM Coding Plan (cota por janela: tokens 5h/semana + MCP mensal).
# GET https://api.z.ai/api/monitor/usage/quota/limit com Authorization: Bearer <key>.
# Credencial, nesta ordem: harness pi → ~/.pi/agent/auth.json .zai.key;
# harness opencode → ~/.local/share/opencode/auth.json .zai.key; env ZAI_API_KEY, Z_AI_API_KEY;
# depois os dois arquivos (pi, opencode). Sem nenhuma → exit 3.
# O token nunca é impresso: vai só para o stdin do curl (-H @-) via usage_http.

provider_kind() { echo windows; }

zai_key() {
  local k="" pi_auth="$HOME/.pi/agent/auth.json" oc_auth="$HOME/.local/share/opencode/auth.json"
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$pi_auth" '.zai.key') ;;
    opencode) k=$(usage_cred_json "$oc_auth" '.zai.key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env ZAI_API_KEY Z_AI_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$pi_auth" '.zai.key')
  [ -n "$k" ] || k=$(usage_cred_json "$oc_auth" '.zai.key')
  printf '%s' "$k"
}

provider_account() { usage_key_account zai ZAI_API_KEY Z_AI_API_KEY; }

provider_fetch() {
  local key; key=$(zai_key)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://api.z.ai/api/monitor/usage/quota/limit"
}
