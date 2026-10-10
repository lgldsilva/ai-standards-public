#!/usr/bin/env bash
# test-ollama-cloud.sh — provider ollama-cloud (Ollama Cloud: créditos incluídos + saldo USD) via
# ai-usage, com fixture real sanitizada + stub HTTP. Chaves são falsas; nenhuma aparece no cache.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../../statusline/usage"
AIU="$ROOT/ai-usage"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"; NOW=1791597600 # 2026-10-10T02:00:00Z (mesmo dia da captura real do fixture)
STUB_COUNT="$T/count"; STUB_BODY="$T/body.json"
export STUB_COUNT STUB_BODY
cp "$FIX/ollama-cloud.json" "$STUB_BODY"
# chaves falsas: existem só em env/arquivos temporários; nunca devem aparecer no cache
K_ENV="ollama-FAKE-env-0001"; K_ENV2="ollama-FAKE-env-0002"; K_OC="ollama-FAKE-oc-0003"; K_PI="ollama-FAKE-pi-0004"

# stub HTTP: valida URL e o header Authorization (stdin) contra STUB_EXPECT; não registra headers
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
hdr=$(cat)
echo x >>"$STUB_COUNT"
[ "$1" = "https://ollama.com/api/balance" ] || exit 22
[ "$hdr" = "Authorization: Bearer ${STUB_EXPECT:-}" ] || exit 22
[ "${STUB_FAIL:-}" = 1 ] && exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"

calls() { [ -f "$STUB_COUNT" ] && wc -l <"$STUB_COUNT" | tr -d ' ' || echo 0; }
reset_cache() { rm -rf "$CACHE" "$STUB_COUNT"; }
# ai-usage em ambiente isolado: $1 = HOME; resto = VAR=val e comando
iso() {
  local h=$1; shift
  env -i PATH="$PATH" HOME="$h" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_HTTP="$T/http" \
    AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 STUB_COUNT="$STUB_COUNT" STUB_BODY="$STUB_BODY" \
    "$@"
}

EMPTY="$T/empty"; mkdir -p "$EMPTY"

echo "== fixture → cache normalizado =="
reset_cache
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "refresh ok" "true" "$(jq -r .ok "$CACHE/ollama-cloud.json")"
check "1 chamada HTTP" 1 "$(calls)"
check "schema v1" \
  '{"v":1,"provider":"ollama-cloud","source":"active","fetched_at":1791597600,"ok":true,"error":null,"plan":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error,plan}' "$CACHE/ollama-cloud.json")"
check "janela mês = included.balance_usd / allowance_usd (99,98% → 100), reset = period.until" \
  '[{"label":"mês","remaining_pct":100,"resets_at":1794067931,"window_s":2678400}]' \
  "$(jq -c .windows "$CACHE/ollama-cloud.json")"
check "purchased 0 → balance null (limpa)" "null" "$(jq -c .balance "$CACHE/ollama-cloud.json")"
check "get plain" "⏳ mês 0% ↻28d14h" "$(iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" "$AIU" get ollama-cloud --plain)"
check "get não refaz a chamada (cache fresco)" 1 "$(calls)"
check "chaves falsas fora do cache" "" \
  "$(grep -rl -e "$K_ENV" -e "$K_ENV2" -e "$K_OC" -e "$K_PI" "$CACHE" 2>/dev/null || true)"

echo "== edge: crédito comprado > 0 + metade incluído (inline) =="
reset_cache
printf '%s' '{"included":{"balance_usd":1.25,"allowance_usd":2.5,"period":{"from":"2026-10-07T16:12:11.447566Z","until":"2026-11-07T16:12:11.447566Z"}},"purchased":{"balance_usd":25}}' >"$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "saldo USD comprado normalizado" '{"amount":25,"currency":"USD"}' "$(jq -c .balance "$CACHE/ollama-cloud.json")"
check "get plain: janela + saldo" "⏳ mês 50%⚠ ↻28d14h 💰 \$25.00" \
  "$(iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" "$AIU" get ollama-cloud --plain)"

echo "== edge: plano legado (session/weekly, inline) =="
reset_cache
printf '%s' '{"included":{"session":{"remaining_percent":75,"resets_at":"2026-10-10T05:00:00Z"},"weekly":{"remaining_percent":40,"resets_at":"2026-10-12T00:00:00Z"}},"purchased":{"balance_usd":0}}' >"$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "session→sessão, weekly→sem; sem saldo" \
  '[{"label":"sessão","remaining_pct":75,"resets_at":1791608400},{"label":"sem","remaining_pct":40,"resets_at":1791763200,"window_s":604800}]' \
  "$(jq -c .windows "$CACHE/ollama-cloud.json")"
check "get plain legado" "⏳ sessão 25% ↻3h00 · sem 60% ↻1d22h" \
  "$(iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" "$AIU" get ollama-cloud --plain)"

echo "== edge: sem allowance e sem compra → sem segmento =="
reset_cache
printf '%s' '{"included":{"balance_usd":0,"allowance_usd":0,"period":null},"purchased":{"balance_usd":0}}' >"$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "ok com janelas e saldo vazios" "true [] null" \
  "$(jq -r '[.ok, (.windows|tostring), (.balance|tostring)] | join(" ")' "$CACHE/ollama-cloud.json")"
check "segmento vazio" "" "$(iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" "$AIU" get ollama-cloud --plain)"

echo "== edge: resposta sem included =="
reset_cache; cp "$FIX/ollama-cloud.json" "$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
printf '%s' '{"error":"unexpected"}' >"$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "sem included: ok:false parse e mantém janela anterior" "false parse 100" \
  "$(jq -r '[.ok, .error, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/ollama-cloud.json")"

echo "== erro HTTP =="
reset_cache; cp "$FIX/ollama-cloud.json" "$STUB_BODY"
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
iso "$EMPTY" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" STUB_FAIL=1 "$AIU" refresh ollama-cloud
check "erro HTTP grava ok:false http e mantém janela anterior" "false http 100" \
  "$(jq -r '[.ok, .error, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/ollama-cloud.json")"

echo "== credencial: ordem e conta (provider_account) =="
CREDS="$T/creds"; mkdir -p "$CREDS/.local/share/opencode"
printf '{"ollama-cloud":{"type":"api","key":"%s"}}' "$K_OC" >"$CREDS/.local/share/opencode/auth.json"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=opencode OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_OC" "$AIU" refresh ollama-cloud
check "harness opencode: auth.json do opencode antes do env (cache ollama-cloud@opencode)" "true" "$(jq -r .ok "$CACHE/ollama-cloud@opencode.json")"
reset_cache
iso "$CREDS" OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "sem harness: OLLAMA_CLOUD_API_KEY antes do arquivo (cache ollama-cloud)" "true" "$(jq -r .ok "$CACHE/ollama-cloud.json")"
reset_cache
iso "$CREDS" OLLAMA_API_KEY="$K_ENV2" STUB_EXPECT="$K_ENV2" "$AIU" refresh ollama-cloud
check "OLLAMA_API_KEY aceito como alias da env" "true" "$(jq -r .ok "$CACHE/ollama-cloud.json")"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=pi OLLAMA_CLOUD_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh ollama-cloud
check "harness pi sem entrada do pi: cai na env (cache ollama-cloud)" "true" "$(jq -r .ok "$CACHE/ollama-cloud.json")"
reset_cache
iso "$CREDS" STUB_EXPECT="$K_OC" "$AIU" refresh ollama-cloud
check "sem harness e sem env: cai no auth.json do opencode (cache ollama-cloud@opencode)" "true" "$(jq -r .ok "$CACHE/ollama-cloud@opencode.json")"

echo "== sem credencial (exit 3 / nocred) =="
reset_cache
# shellcheck disable=SC2016  # o corpo do bash -c expande $1 no filho, de propósito
rc=$(env -i PATH="$PATH" HOME="$EMPTY" bash -c '. "$1/lib/common.sh"; . "$1/providers/ollama-cloud.sh"; provider_fetch >/dev/null 2>&1; echo $?' _ "$ROOT")
check "provider_fetch sem credencial sai com 3" "3" "$rc"
iso "$EMPTY" "$AIU" refresh ollama-cloud
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/ollama-cloud.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred: get plain vazio" "" "$(iso "$EMPTY" "$AIU" get ollama-cloud --plain)"

exit $FAILED
