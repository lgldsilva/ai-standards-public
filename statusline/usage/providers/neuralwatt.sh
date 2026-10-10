#!/usr/bin/env bash
# neuralwatt — saldo pré-pago em USD + janelas da assinatura (kWh) e do limite da chave (CodexBar
# docs/neuralwatt.md). GET https://api.neuralwatt.com/v1/quota com Authorization: Bearer <key>.
# Credencial, nesta ordem: harness (opencode `.neuralwatt.key`; pi se existir) → env NEURALWATT_API_KEY
# → arquivo opencode → arquivo pi. A chave só segue para o stdin do curl (-H @-) via usage_http;
# nunca é impressa. Host fixo: a chave nunca vai para outro endereço.

provider_kind() { echo balance; }

neuralwatt_key() {
  local k=""
  case "$(usage_harness)" in
    opencode) k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.neuralwatt.key') ;;
    pi)       k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.neuralwatt.key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env NEURALWATT_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.neuralwatt.key')
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.neuralwatt.key')
  printf '%s' "$k"
}

provider_account() { usage_key_account neuralwatt NEURALWATT_API_KEY; }

provider_fetch() {
  local key
  key=$(neuralwatt_key)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://api.neuralwatt.com/v1/quota"
}
