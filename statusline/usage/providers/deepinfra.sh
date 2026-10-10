#!/usr/bin/env bash
# deepinfra — saldo pré-pago e limite de gasto mensal (DeepInfra, API-only). Duas GET de billing,
# como o CodexBar (docs/deepinfra.md):
#   GET https://api.deepinfra.com/payment/checklist?compute_owed=true  (stripe_balance, limit, suspensão)
#   GET https://api.deepinfra.com/payment/usage?from=current           (gasto do mês corrente)
# Credencial, nesta ordem: harness (opencode `.deepinfra.key`; pi se existir) → env DEEPINFRA_API_KEY
# (ou DEEPINFRA_TOKEN) → arquivo opencode → arquivo pi. A chave só segue para o stdin do curl (-H @-);
# nunca é impressa. provider_fetch junta as duas respostas em {"checklist":...,"usage":...}.

provider_kind() { echo balance; }

deepinfra_key() {
  local k=""
  case "$(usage_harness)" in
    opencode) k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.deepinfra.key') ;;
    pi)       k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.deepinfra.key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env DEEPINFRA_API_KEY DEEPINFRA_TOKEN)
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.local/share/opencode/auth.json" '.deepinfra.key')
  [ -n "$k" ] || k=$(usage_cred_json "$HOME/.pi/agent/auth.json" '.deepinfra.key')
  printf '%s' "$k"
}

provider_account() { usage_key_account deepinfra DEEPINFRA_API_KEY DEEPINFRA_TOKEN; }

provider_fetch() {
  local key chk use
  key=$(deepinfra_key)
  [ -n "$key" ] || return 3
  chk=$(printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://api.deepinfra.com/payment/checklist?compute_owed=true") || return 1
  use=$(printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://api.deepinfra.com/payment/usage?from=current") || return 1
  # junta sem passar os corpos por argv; JSON inválido cai no parse do jq (grava ok:false)
  printf '{"checklist":%s,"usage":%s}' "$chk" "$use"
}
