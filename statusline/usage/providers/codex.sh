#!/usr/bin/env bash
# codex.sh — cota de assinatura ChatGPT (Codex): janelas 5h e semanal.
# Fonte primária: último evento token_count (rate_limits) do rollout local, sem rede.
# Fallback: GET chatgpt.com/backend-api/wham/usage com o token JÁ existente, só leitura
# (nunca refresh, nunca grava auth.json). Nunca imprime nem grava token.
# Headers de resposta do Codex: codex.headers.jq (ingest passivo).

provider_kind() { echo windows; }

codex_home() { printf '%s' "${CODEX_HOME:-$HOME/.codex}"; }

# YYYY/MM/DD de N dias atrás (data local). GNU date; BSD date como fallback.
codex_day_dir() {
  date -d "-$1 days" +%Y/%m/%d 2>/dev/null || date -v-"$1"d +%Y/%m/%d 2>/dev/null
}

# Último objeto rate_limits (evento token_count) do rollout mais recente.
# Pastas: hoje + 7 dias anteriores. Ordem: mtime (ls -t), no máximo 8 arquivos.
codex_local_rate_limits() {
  local base i d files f line rl
  base="$(codex_home)/sessions"
  set --
  for i in 0 1 2 3 4 5 6 7; do
    d=$(codex_day_dir "$i")
    [ -n "$d" ] && set -- "$@" "$base/$d"/rollout-*.jsonl
  done
  # shellcheck disable=SC2012  # ls -t é o pedido: mtime entre globs de pastas recentes (nomes sem espaço)
  files=$(ls -t "$@" 2>/dev/null | head -n 8)
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    line=$(grep -F '"rate_limits":{' "$f" 2>/dev/null | tail -n 1)
    rl=$(printf '%s' "$line" | jq -c 'select(.payload.type == "token_count") | .payload.rate_limits | select(type == "object")' 2>/dev/null)
    if [ -n "$rl" ]; then printf '%s\n' "$rl"; return 0; fi
  done <<<"$files"
  return 1
}

# rc 0 só se primary E secondary existem e nenhum expirou (dado local completo).
codex_all_fresh() {
  printf '%s' "$1" | jq -e --argjson now "$(usage_now)" \
    '[.primary, .secondary] | map(select(type == "object" and .resets_at != null and .resets_at > $now)) | length == 2' \
    >/dev/null 2>&1
}

# Envelope para codex.jq (source=local). Argumento: objeto rate_limits.
codex_wrap() {
  jq -cn --argjson rl "$1" '{source: "local", rate_limits: $rl}'
}

# rc 0 se o corpo tem o objeto rate_limit esperado do wham (200 com HTML não passa).
codex_wham_ok() {
  printf '%s' "$1" | jq -e '.rate_limit | type == "object"' >/dev/null 2>&1
}

# Fallback de rede. Credencial só é lida; o token vai por stdin do curl (-H @-), nunca em argv.
codex_wham() {
  local f tok acc
  if [ "$(provider_account)" = pi ]; then
    f="$HOME/.pi/agent/auth.json"
    tok=$(usage_cred_json "$f" '.["openai-codex"].access')
    acc=$(usage_cred_json "$f" '.["openai-codex"].accountId')
  else
    f="$(codex_home)/auth.json"
    tok=$(usage_cred_json "$f" '.tokens.access_token')
    acc=$(usage_cred_json "$f" '.tokens.account_id')
  fi
  [ -n "$tok" ] || return 3
  {
    printf 'Authorization: Bearer %s\n' "$tok"
    [ -z "$acc" ] || printf 'ChatGPT-Account-Id: %s\n' "$acc"
    printf 'Accept: application/json\n'
  } | usage_http "https://chatgpt.com/backend-api/wham/usage"
}

# Credencial do pi (harness pi, openai-codex com access válido) → conta "pi"; senão a do Codex CLI.
provider_account() {
  if [ "${AI_USAGE_HARNESS:-}" = pi ] && usage_auth_has "$HOME/.pi/agent/auth.json" openai-codex access \
     && usage_obj_expires_ok; then
    echo pi
  else
    echo default
  fi
}

# Regra: local só se TODAS as janelas (primary e secondary) ainda não resetaram.
# Caso contrário, wham. Se o wham falhar, usa o parcial local (codex.jq descarta o expirado no render).
provider_fetch() {
  local rl body rc
  rl=""
  # rollouts locais são da conta do Codex CLI: com a conta do pi só vale o wham
  [ "$(provider_account)" = pi ] || rl=$(codex_local_rate_limits) || rl=""
  if [ -n "$rl" ] && codex_all_fresh "$rl"; then
    codex_wrap "$rl"; return 0
  fi
  body=$(codex_wham); rc=$?
  if [ "$rc" -eq 0 ] && codex_wham_ok "$body"; then
    printf '%s' "$body"; return 0
  fi
  [ "$rc" -eq 0 ] && rc=1
  if [ -n "$rl" ]; then codex_wrap "$rl"; return 0; fi
  return "$rc"
}
