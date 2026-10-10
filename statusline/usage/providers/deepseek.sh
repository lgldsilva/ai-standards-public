#!/usr/bin/env bash
# deepseek — saldo da conta (kind balance). GET https://api.deepseek.com/user/balance
# Credencial, nesta ordem: arquivo do harness (pi ou opencode) → env DEEPSEEK_API_KEY →
# arquivos pi e opencode. A chave só segue para o stdin do curl (-H @-); nunca é impressa.

provider_kind() { echo balance; }

deepseek_key() {
  local k=""
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.deepseek.key') ;;
    opencode) k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.deepseek.key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env DEEPSEEK_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.deepseek.key')
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.deepseek.key')
  printf '%s' "$k"
}

provider_account() { usage_key_account deepseek DEEPSEEK_API_KEY; }

provider_fetch() {
  local key
  key=$(deepseek_key)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://api.deepseek.com/user/balance"
}
