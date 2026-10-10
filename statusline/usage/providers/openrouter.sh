#!/usr/bin/env bash
# openrouter — saldo da conta (kind balance).
# GET https://openrouter.ai/api/v1/credits (total_credits - total_usage); se falhar,
# GET https://openrouter.ai/api/v1/key (limit_remaining, só com limite definido).
# Credencial, nesta ordem: arquivo do harness (pi ou opencode) → env OPENROUTER_API_KEY →
# arquivos pi e opencode. A chave só segue para o stdin do curl (-H @-); nunca é impressa.

provider_kind() { echo balance; }

openrouter_key() {
  local k=""
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.openrouter.key') ;;
    opencode) k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.openrouter.key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env OPENROUTER_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.openrouter.key')
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.openrouter.key')
  printf '%s' "$k"
}

provider_account() { usage_key_account openrouter OPENROUTER_API_KEY; }

provider_fetch() {
  local key body
  key=$(openrouter_key)
  [ -n "$key" ] || return 3
  if body=$(printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://openrouter.ai/api/v1/credits") \
     && [ -n "$body" ]; then
    printf '%s' "$body"
    return 0
  fi
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://openrouter.ai/api/v1/key"
}
