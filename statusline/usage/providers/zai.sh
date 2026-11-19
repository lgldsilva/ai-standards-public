#!/usr/bin/env bash
# zai — Z.ai GLM Coding Plan (cota por janela: tokens 5h/semana + MCP mensal).
# GET https://api.z.ai/api/monitor/usage/quota/limit com Authorization: Bearer <key>.
# Candidatos de credencial, nesta ordem: auth.json do harness (pi/opencode) .zai.key;
# env ZAI_API_KEY, Z_AI_API_KEY; auth.json do pi; auth.json do opencode. Duplicatas caem fora.
# A autenticação da Z.AI falha com HTTP 200 e success:false (não 401): o fetch testa o payload
# de cada candidato e só tenta a próxima chave quando o corpo não representa sucesso.
# Sem nenhuma → exit 3; tudo tentado e recusado → exit do último HTTP (ou 1 para payload ruim).
# O token nunca é impresso: vai só para o stdin do curl (-H @-) via usage_http.

provider_kind() { echo windows; }

ZAI_QUOTA_URL="https://api.z.ai/api/monitor/usage/quota/limit"

zai_keys() {
  local k="" pi_auth="$HOME/.pi/agent/auth.json" oc_auth="$HOME/.local/share/opencode/auth.json"
  case "$(usage_harness)" in
    pi)       k=$(usage_cred_json "$pi_auth" '.zai.key') ;;
    opencode) k=$(usage_cred_json "$oc_auth" '.zai.key') ;;
  esac
  {
    [ -n "$k" ] && printf '%s\n' "$k"
    [ -n "${ZAI_API_KEY:-}" ] && printf '%s\n' "$ZAI_API_KEY"
    [ -n "${Z_AI_API_KEY:-}" ] && printf '%s\n' "$Z_AI_API_KEY"
    k=$(usage_cred_json "$pi_auth" '.zai.key'); [ -n "$k" ] && printf '%s\n' "$k"
    k=$(usage_cred_json "$oc_auth" '.zai.key'); [ -n "$k" ] && printf '%s\n' "$k"
  } | awk 'NF && !seen[$0]++'
}

provider_account() { usage_key_account zai ZAI_API_KEY Z_AI_API_KEY; }

# Corpo representa sucesso real? (200 + success:false é recusa de auth, não sucesso)
zai_body_ok() {
  jq -e '.success == true and ((.code // 200) == 200) and (.data.limits | type == "array")' >/dev/null 2>&1
}

provider_fetch() {
  local key rc="" body
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    body=$(printf 'Authorization: Bearer %s\n' "$key" | usage_http "$ZAI_QUOTA_URL") && rc=0 || rc=$?
    if [ "$rc" -eq 0 ] && printf '%s' "$body" | zai_body_ok; then
      printf '%s' "$body"
      return 0
    fi
    [ "$rc" -eq 0 ] && rc=1 # HTTP ok mas payload recusado: próxima chave; esgotado → 1
  done < <(zai_keys)
  [ -n "$rc" ] && return "$rc"
  return 3
}
