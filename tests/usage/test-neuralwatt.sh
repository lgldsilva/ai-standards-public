#!/usr/bin/env bash
# test-neuralwatt.sh — provider neuralwatt (saldo pré-pago USD + janelas kWh/limite da chave) via
# ai-usage, com fixture sanitizada do /v1/quota real e stub HTTP. Standalone. Chaves são falsas;
# o ambiente real é isolado (env -i).
# shellcheck disable=SC2012,SC2016,SC2119,SC2120  # SC2016: "$" literal esperado na saída renderizada
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AIU="$DIR/../../statusline/usage/ai-usage"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"; NOW=1791585211 # instante da captura real que gerou a fixture
KEY="FAKE-NEURALWATT-KEY-0000"
STUB_BODY="$FIX/neuralwatt.json"

# stub HTTP: registra URL e se o Authorization chegou com STUB_KEY (nunca registra o valor)
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo "$1" >>"$STUB_URLS"
hdr=$(cat)
if [ "$hdr" = "Authorization: Bearer $STUB_KEY" ]; then echo auth-ok >>"$STUB_AUTH"; else echo auth-bad >>"$STUB_AUTH"; fi
[ "${STUB_FAIL:-}" = 1 ] && exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"
export STUB_URLS="$T/urls" STUB_AUTH="$T/auth"
calls() { [ -f "$STUB_URLS" ] && wc -l <"$STUB_URLS" | tr -d ' ' || echo 0; }
reset_cache() { rm -rf "$CACHE" "$STUB_URLS" "$STUB_AUTH"; }

# ambiente isolado: só o que está aqui chega ao ai-usage; args extras (VAR=val) sobrescrevem
uenv() {
  env -i PATH="$PATH" HOME="${H:-$T/home}" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 \
    STUB_URLS="$STUB_URLS" STUB_AUTH="$STUB_AUTH" STUB_BODY="$STUB_BODY" \
    STUB_KEY="$KEY" STUB_FAIL="${STUB_FAIL:-}" "$@"
}
mkdir -p "$T/home"

echo "== neuralwatt: normalização (fixture real sanitizada) =="
reset_cache
uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt; rc=$?
check "refresh sai 0" 0 "$rc"
check "1 chamada HTTP" 1 "$(calls)"
check "endpoint /v1/quota (host fixo)" "https://api.neuralwatt.com/v1/quota" "$(head -n1 "$STUB_URLS")"
check "Authorization enviado (via stdin)" "auth-ok" "$(cat "$STUB_AUTH")"
check "cache ok/provider/source" "true neuralwatt active" "$(jq -r '[.ok, .provider, .source] | join(" ")' "$CACHE/neuralwatt.json")"
check "schema v1 (campos)" '{"v":1,"provider":"neuralwatt","source":"active","fetched_at":1791585211,"ok":true,"error":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error}' "$CACHE/neuralwatt.json")"
check "saldo pré-pago 0 em USD (sem assinatura: sem janela kWh)" "true USD" \
  "$(jq -r '[(.balance.amount == 0), .balance.currency] | join(" ")' "$CACHE/neuralwatt.json")"
check "sem janelas e sem plano (subscription/allowance null)" "0 null" \
  "$(jq -r '[(.windows | length), .plan] | map(tostring) | join(" ")' "$CACHE/neuralwatt.json")"
check "get --plain segmento" '💰 $0.00' "$(uenv NEURALWATT_API_KEY="$KEY" "$AIU" get neuralwatt --plain)"
check "get não refaz a chamada (cache fresco)" 1 "$(calls)"
check "dir do cache 0700" "drwx------" "$(ls -ld "$CACHE" | cut -c1-10)"
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/neuralwatt.json" | cut -c1-10)"
if grep -rq -- "$KEY" "$CACHE"; then fail "chave encontrada no cache"; else pass "chave fora do cache"; fi

echo "== neuralwatt: assinatura kWh + limite da chave (sintético segundo docs CodexBar) =="
SYN="$T/syn.json"
printf '%s' '{"balance":{"credits_remaining_usd":7.5},"subscription":{"plan":"pro","kwh_included":100,"kwh_used":25,"kwh_remaining":75,"current_period_end":"2026-11-01T00:00:00Z"},"key":{"name":"fake","allowance":{"limit_usd":20,"spent_usd":5,"period":"monthly"}}}' >"$SYN"
reset_cache
STUB_BODY="$SYN" uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "janelas: kWh 75% (reset = fim do período) e limite mensal 75% (rótulo mês)" \
  '[{"label":"kWh","remaining_pct":75,"resets_at":1793491200},{"label":"mês","remaining_pct":75,"resets_at":null,"window_s":2592000}]' \
  "$(jq -c .windows "$CACHE/neuralwatt.json")"
check "plano do subscription e saldo 7.5" "pro 7.5" "$(jq -r '[.plan, (.balance.amount | tostring)] | join(" ")' "$CACHE/neuralwatt.json")"
check "get plain: kWh com reset, limite e saldo" "⏳ kWh 25% ↻22d1h · mês 25% 💰 \$7.50" \
  "$(uenv NEURALWATT_API_KEY="$KEY" "$AIU" get neuralwatt --plain)"

echo "== neuralwatt: edge (uso acima do limite, período desconhecido, subscription sem período) =="
printf '%s' '{"balance":{"credits_remaining_usd":0},"subscription":{"plan":null,"kwh_included":10,"kwh_used":15,"current_period_end":1793491200},"key":{"allowance":{"limit_usd":5,"spent_usd":1,"period":"yearly"}}}' >"$SYN"
reset_cache
STUB_BODY="$SYN" uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "uso > incluído clampa em 0%; período desconhecido vira rótulo \"limite\"" \
  '[{"label":"kWh","remaining_pct":0,"resets_at":1793491200},{"label":"limite","remaining_pct":80,"resets_at":null}]' \
  "$(jq -c .windows "$CACHE/neuralwatt.json")"
printf '%s' '{"balance":{"credits_remaining_usd":2},"subscription":{"kwh_included":0,"kwh_used":0},"key":{"allowance":{"limit_usd":0,"spent_usd":0,"period":"monthly"}}}' >"$SYN"
reset_cache
STUB_BODY="$SYN" uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "incluído 0 e limite 0 não geram janelas" "0" "$(jq -r '.windows | length' "$CACHE/neuralwatt.json")"

echo "== neuralwatt: erro HTTP =="
reset_cache
uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
STUB_FAIL=1 uenv NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "erro HTTP grava ok:false http e mantém saldo anterior" "false http true" \
  "$(jq -r '[.ok, .error, (.balance.amount == 0)] | map(tostring) | join(" ")' "$CACHE/neuralwatt.json")"

echo "== neuralwatt: ordem de credenciais =="
mkdir -p "$T/home/.local/share/opencode"
printf '%s' '{"neuralwatt":{"type":"api_key","key":"FAKE-OC-KEY-2222"}}' >"$T/home/.local/share/opencode/auth.json"
reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 AI_USAGE_HARNESS=opencode NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "harness opencode: arquivo do harness vence a env" "auth-ok" "$(tail -n1 "$STUB_AUTH")"
check "harness opencode: cache por conta (neuralwatt@opencode.json)" "true" "$(test -f "$CACHE/neuralwatt@opencode.json" && echo true)"
reset_cache
uenv STUB_KEY="$KEY" NEURALWATT_API_KEY="$KEY" "$AIU" refresh neuralwatt
check "sem harness: env vence o arquivo" "auth-ok" "$(tail -n1 "$STUB_AUTH")"
reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 "$AIU" refresh neuralwatt
check "sem harness e sem env: cai no arquivo opencode" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

echo "== neuralwatt: nocred =="
reset_cache; H="$T/emptyhome" uenv "$AIU" refresh neuralwatt; rc=$?
check "nocred sai 0" 0 "$rc"
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/neuralwatt.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred segmento vazio" "" "$(H="$T/emptyhome" uenv "$AIU" get neuralwatt --plain)"

exit $FAILED
