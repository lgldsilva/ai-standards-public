#!/usr/bin/env bash
# xai.sh — SuperGrok (assinatura do Grok CLI; OAuth de pi/opencode) → cota semanal + saldo pré-pago.
# Primário: GET https://cli-chat-proxy.grok.com/v1/billing?format=credits
#   (Authorization: Bearer <token>, x-xai-token-auth: xai-grok-cli). Endpoint NÃO documentado
#   (engenharia reversa; referência: CodexBar docs/grok.md).
# Fallback de saldo (só sem billing utilizável): management-api.x.ai prepaid/balance, ativo apenas
#   com XAI_MANAGEMENT_KEY e XAI_TEAM_ID. total.val (centavos USD como string); negativo = crédito.
# Credenciais: só leitura (sem refresh, sem escrita). Token com expiração em < 60 s conta como
#   expirado; expiração ausente/ilegível deixa o servidor decidir (igual ao claude.sh).
#   Nenhuma fonte válida → exit 3.
# Ordem das fontes segue o harness: grok → pi → opencode (pi e opencode invertem a primeira).
# Uma única escolha de fonte (xai_pick) alimenta provider_account e provider_fetch: a conta do
# cache é sempre a fonte que de fato forneceu o token.

provider_kind() { echo windows; }

XAI_BILLING_URL="https://cli-chat-proxy.grok.com/v1/billing?format=credits"
XAI_MGMT_URL="https://management-api.x.ai/v1/billing/teams"

# Filtros: devolvem o token da fonte se ele é string não vazia e não expira em < 60 s.
# shellcheck disable=SC2016  # filtros jq: $now vem de --argjson
XAI_GROK_FILTER='include "norm";
  [ to_entries[] | select(.key | startswith("https://auth.x.ai::")) | .value
    | select(type == "object" and (.key | type) == "string" and (.key | length) > 0)
    | {t: .key, e: (.expires_at | to_epoch)} ]
  | map(select(.e == null or .e > ($now + 60))) | .[0].t // empty'
# shellcheck disable=SC2016
XAI_OAUTH_FILTER='include "norm";
  .xai | select(type == "object" and .type == "oauth" and (.access | type) == "string" and (.access | length) > 0)
  | {t: .access, e: (.expires | to_epoch)} | select(.e == null or .e > ($now + 60)) | .t'

# xai_read_cred FONTE → token (vazio se ausente, ilegível, sem token válido ou expirado)
xai_read_cred() {
  local f filt
  case "$1" in
    grok)     f="${GROK_HOME:-${HOME:-}/.grok}/auth.json"; filt=$XAI_GROK_FILTER ;;
    pi)       f="${HOME:-}/.pi/agent/auth.json"; filt=$XAI_OAUTH_FILTER ;;
    opencode) f="${XDG_DATA_HOME:-${HOME:-}/.local/share}/opencode/auth.json"; filt=$XAI_OAUTH_FILTER ;;
    *) return 0 ;;
  esac
  [ -r "$f" ] || return 0
  jq -r -L "$USAGE_ROOT/lib" --argjson now "$(usage_now)" "$filt" "$f" 2>/dev/null || true
}

# xai_order → fontes na ordem do harness
xai_order() {
  case "$(usage_harness)" in
    pi)       echo "pi grok opencode" ;;
    opencode) echo "opencode pi grok" ;;
    *)        echo "grok pi opencode" ;;
  esac
}

# xai_pick → define XAI_SRC e XAI_TOKEN com a 1ª fonte que tem token válido; 1 se nenhuma.
xai_pick() {
  local src t
  XAI_SRC=""; XAI_TOKEN=""
  for src in $(xai_order); do
    t=$(xai_read_cred "$src")
    if [ -n "$t" ]; then XAI_SRC=$src; XAI_TOKEN=$t; return 0; fi
  done
  return 1
}

# Conta do cache: pi/opencode só quando a fonte escolhida é a deles; grok ou nenhuma = default.
provider_account() {
  xai_pick || { echo default; return 0; }
  case "$XAI_SRC" in
    pi|opencode) echo "$XAI_SRC" ;;
    *)           echo default ;;
  esac
}

# xai_prepaid → corpo do saldo (management API); 3 sem chave/team válidos
xai_prepaid() {
  local key tid
  key=$(usage_cred_env XAI_MANAGEMENT_KEY); tid=$(usage_cred_env XAI_TEAM_ID)
  [ -n "$key" ] && [ -n "$tid" ] || return 3
  case "$tid" in *[!A-Za-z0-9_-]*) return 3 ;; esac
  printf 'Authorization: Bearer %s\nAccept: application/json\n' "$key" \
    | usage_http "$XAI_MGMT_URL/$tid/prepaid/balance"
}

provider_fetch() {
  local body rc=3 pre prc
  if xai_pick; then
    body=$(printf 'Authorization: Bearer %s\nx-xai-token-auth: xai-grok-cli\nAccept: application/json\n' "$XAI_TOKEN" \
      | usage_http "$XAI_BILLING_URL"); rc=$?
    if [ "$rc" -eq 0 ] && [ -n "$body" ]; then printf '%s' "$body"; return 0; fi
    [ "$rc" -eq 0 ] && rc=1
  fi
  pre=$(xai_prepaid); prc=$?
  # sem chave de management (3): vale o erro do billing (3 = nocred; outro = http)
  [ "$prc" -eq 3 ] && return "$rc"
  if [ "$prc" -ne 0 ] || [ -z "$pre" ]; then return 1; fi
  printf '%s' "$pre" | jq -c '{managementPrepaid: .}'
}
