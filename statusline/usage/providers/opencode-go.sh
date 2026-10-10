#!/usr/bin/env bash
# opencode-go — OpenCode Go (assinatura): cotas rolling 5h / semanal / mensal (kind windows).
# GET https://opencode.ai/zen/go/v1/usage com Authorization: Bearer <key> (API pública do Go;
# o console web usa cookies e não entra aqui). Chave do Go é separada da chave Zen (`opencode`):
# a chave Zen recebe 403 "OpenCode Go subscription required", então NÃO há fallback para
# OPENCODE_API_KEY. Credencial, nesta ordem: harness pi/opencode → env OPENCODE_GO_API_KEY →
# ~/.pi/agent/auth.json → ~/.local/share/opencode/auth.json (chave "opencode-go"). Sem → exit 3.
# O token só segue para o stdin do curl (-H @-) via usage_http; nunca é impresso nem gravado.

provider_kind() { echo windows; }

opencode_go_key() {
  local k="" pi_auth="$HOME/.pi/agent/auth.json" oc_auth="$HOME/.local/share/opencode/auth.json"
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$pi_auth" '.["opencode-go"].key') ;;
    opencode) k=$(usage_cred_json "$oc_auth" '.["opencode-go"].key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env OPENCODE_GO_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$pi_auth" '.["opencode-go"].key')
  [ -n "$k" ] || k=$(usage_cred_json "$oc_auth" '.["opencode-go"].key')
  printf '%s' "$k"
}

provider_account() { usage_key_account opencode-go OPENCODE_GO_API_KEY; }

provider_fetch() {
  local key; key=$(opencode_go_key)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://opencode.ai/zen/go/v1/usage"
}
