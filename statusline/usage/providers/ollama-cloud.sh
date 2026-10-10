#!/usr/bin/env bash
# ollama-cloud — Ollama Cloud: créditos incluídos no período (janela) e comprados (saldo USD).
# GET https://ollama.com/api/balance com Authorization: Bearer <key> (docs oficiais:
# docs.ollama.com/api/balance). O CodexBar diz que a API não expõe cota; a doc oficial atual expõe.
# Credencial, nesta ordem: harness pi/opencode → env OLLAMA_CLOUD_API_KEY, OLLAMA_API_KEY →
# ~/.pi/agent/auth.json → ~/.local/share/opencode/auth.json (chave "ollama-cloud"). Sem → exit 3.
# O token só segue para o stdin do curl (-H @-) via usage_http; nunca é impresso nem gravado.

provider_kind() { echo windows; }

ollama_cloud_key() {
  local k="" pi_auth="$HOME/.pi/agent/auth.json" oc_auth="$HOME/.local/share/opencode/auth.json"
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$pi_auth" '.["ollama-cloud"].key') ;;
    opencode) k=$(usage_cred_json "$oc_auth" '.["ollama-cloud"].key') ;;
  esac
  [ -n "$k" ] || k=$(usage_cred_env OLLAMA_CLOUD_API_KEY OLLAMA_API_KEY)
  [ -n "$k" ] || k=$(usage_cred_json "$pi_auth" '.["ollama-cloud"].key')
  [ -n "$k" ] || k=$(usage_cred_json "$oc_auth" '.["ollama-cloud"].key')
  printf '%s' "$k"
}

provider_account() { usage_key_account ollama-cloud OLLAMA_CLOUD_API_KEY OLLAMA_API_KEY; }

provider_fetch() {
  local key; key=$(ollama_cloud_key)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://ollama.com/api/balance"
}
