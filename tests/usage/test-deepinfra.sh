#!/usr/bin/env bash
# test-deepinfra.sh — provider deepinfra (saldo pré-pago + limite de gasto mensal) via ai-usage, com
# stub HTTP por URL e fixtures sanitizadas do billing real. Standalone (tests/test-usage.sh não roda
# este arquivo). Chaves são falsas; o ambiente real é isolado (env -i).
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
CACHE="$T/cache"; NOW=1791585211 # instante da captura real que gerou as fixtures
KEY="FAKE-DEEPINFRA-KEY-0000"
export STUB_CHECK="$FIX/deepinfra-checklist.json" STUB_USAGE="$FIX/deepinfra-usage.json"

# stub HTTP: registra URL e se o Authorization chegou com STUB_KEY (nunca registra o valor);
# roteia por URL (checklist / usage); STUB_FAIL=<trecho da URL> falha essa chamada (HTTP 22).
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo "$1" >>"$STUB_URLS"
hdr=$(cat)
if [ "$hdr" = "Authorization: Bearer $STUB_KEY" ]; then echo auth-ok >>"$STUB_AUTH"; else echo auth-bad >>"$STUB_AUTH"; fi
if [ -n "${STUB_FAIL:-}" ]; then case "$1" in *"$STUB_FAIL"*) exit 22 ;; esac; fi
case "$1" in
  *"/payment/checklist"*) cat "$STUB_CHECK" ;;
  *"/payment/usage"*) cat "$STUB_USAGE" ;;
  *) exit 22 ;;
esac
STUB
chmod +x "$T/http"
export STUB_URLS="$T/urls" STUB_AUTH="$T/auth"
calls() { [ -f "$STUB_URLS" ] && wc -l <"$STUB_URLS" | tr -d ' ' || echo 0; }
reset_cache() { rm -rf "$CACHE" "$STUB_URLS" "$STUB_AUTH"; }

# ambiente isolado: só o que está aqui chega ao ai-usage; args extras (VAR=val) sobrescrevem
uenv() {
  env -i PATH="$PATH" HOME="${H:-$T/home}" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 \
    STUB_URLS="$STUB_URLS" STUB_AUTH="$STUB_AUTH" STUB_CHECK="$STUB_CHECK" STUB_USAGE="$STUB_USAGE" \
    STUB_KEY="$KEY" STUB_FAIL="${STUB_FAIL:-}" "$@"
}
mkdir -p "$T/home"

echo "== deepinfra: normalização (fixtures reais sanitizadas) =="
reset_cache
uenv DEEPINFRA_API_KEY="$KEY" "$AIU" refresh deepinfra; rc=$?
check "refresh sai 0" 0 "$rc"
check "2 chamadas HTTP (checklist + usage)" 2 "$(calls)"
check "endpoint 1: checklist com compute_owed" "https://api.deepinfra.com/payment/checklist?compute_owed=true" "$(sed -n 1p "$STUB_URLS")"
check "endpoint 2: usage do mês corrente" "https://api.deepinfra.com/payment/usage?from=current" "$(sed -n 2p "$STUB_URLS")"
check "Authorization enviado nas duas (via stdin)" "2 0" "$(grep -c auth-ok "$STUB_AUTH") $(grep -c auth-bad "$STUB_AUTH")"
check "cache ok/provider/source" "true deepinfra active" "$(jq -r '[.ok, .provider, .source] | join(" ")' "$CACHE/deepinfra.json")"
check "schema v1 (campos)" '{"v":1,"provider":"deepinfra","source":"active","fetched_at":1791585211,"ok":true,"error":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error}' "$CACHE/deepinfra.json")"
check "saldo zero (stripe_balance 0) em USD" "true USD" \
  "$(jq -r '[(.balance.amount == 0), .balance.currency] | join(" ")' "$CACHE/deepinfra.json")"
check "sem limite de gasto: sem janelas, sem plano" "0 null" "$(jq -r '[(.windows | length), .plan] | map(tostring) | join(" ")' "$CACHE/deepinfra.json")"
check "get --plain segmento" '💰 $0.00' "$(uenv DEEPINFRA_API_KEY="$KEY" "$AIU" get deepinfra --plain)"
check "get não refaz a chamada (cache fresco)" 2 "$(calls)"
check "dir do cache 0700" "drwx------" "$(ls -ld "$CACHE" | cut -c1-10)"
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/deepinfra.json" | cut -c1-10)"
if grep -rq -- "$KEY" "$CACHE"; then fail "chave encontrada no cache"; else pass "chave fora do cache"; fi
if grep -rqi -e "line1" -e "postal_code" "$CACHE"; then fail "endereço de cobrança no cache"; else pass "sem dados pessoais de cobrança no cache"; fi

echo "== deepinfra: limite de gasto e saldo devido (sintético a partir da fixture) =="
jq '.stripe_balance = -12.5 | .limit = 50' "$FIX/deepinfra-checklist.json" >"$T/check-limit.json"
jq '.months[0].total_cost = 10' "$FIX/deepinfra-usage.json" >"$T/usage-spend.json"
reset_cache
STUB_CHECK="$T/check-limit.json" STUB_USAGE="$T/usage-spend.json" uenv DEEPINFRA_API_KEY="$KEY" "$AIU" refresh deepinfra
check "limite de gasto não vira janela (unidade de limit não documentada)" \
  '[]' "$(jq -c .windows "$CACHE/deepinfra.json")"
check "saldo pré-pago = -stripe_balance (12.5)" "true USD" \
  "$(jq -r '[(.balance.amount == 12.5), .balance.currency] | join(" ")' "$CACHE/deepinfra.json")"
check "get plain: só saldo" "💰 \$12.50" \
  "$(uenv DEEPINFRA_API_KEY="$KEY" "$AIU" get deepinfra --plain)"

echo "== deepinfra: valor devido (stripe_balance positivo) e limite zero =="
jq '.stripe_balance = 3 | .limit = "0"' "$FIX/deepinfra-checklist.json" >"$T/check-owed.json"
reset_cache
STUB_CHECK="$T/check-owed.json" uenv DEEPINFRA_API_KEY="$KEY" "$AIU" refresh deepinfra
check "stripe_balance positivo = dívida: amount -3" "true" \
  "$(jq -r '.balance.amount == -3' "$CACHE/deepinfra.json")"
check "limite \"0\" não gera janela" "0" "$(jq -r '.windows | length' "$CACHE/deepinfra.json")"

echo "== deepinfra: erro em uma das duas chamadas =="
reset_cache
STUB_CHECK="$T/check-limit.json" STUB_USAGE="$T/usage-spend.json" uenv DEEPINFRA_API_KEY="$KEY" "$AIU" refresh deepinfra
STUB_FAIL=payment/usage uenv DEEPINFRA_API_KEY="$KEY" STUB_CHECK="$T/check-limit.json" STUB_USAGE="$T/usage-spend.json" "$AIU" refresh deepinfra
check "usage falha (ex.: 412): ok:false http e mantém o saldo anterior" "false http 12.5 0" \
  "$(jq -r '[.ok, .error, .balance.amount, (.windows | length)] | map(tostring) | join(" ")' "$CACHE/deepinfra.json")"
STUB_FAIL=payment/checklist uenv DEEPINFRA_API_KEY="$KEY" STUB_CHECK="$T/check-limit.json" STUB_USAGE="$T/usage-spend.json" "$AIU" refresh deepinfra
check "checklist falha: ok:false http (as duas são obrigatórias)" "false http" \
  "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/deepinfra.json")"

echo "== deepinfra: ordem de credenciais =="
mkdir -p "$T/home/.local/share/opencode" "$T/home/.pi/agent"
printf '%s' '{"deepinfra":{"type":"api_key","key":"FAKE-OC-KEY-2222"}}' >"$T/home/.local/share/opencode/auth.json"
printf '%s' '{"deepinfra":{"type":"api_key","key":"FAKE-PI-KEY-1111"}}' >"$T/home/.pi/agent/auth.json"

reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 AI_USAGE_HARNESS=opencode DEEPINFRA_API_KEY="$KEY" "$AIU" refresh deepinfra
check "harness opencode: arquivo do harness vence a env" "auth-ok" "$(tail -n1 "$STUB_AUTH")"
check "harness opencode: cache por conta (deepinfra@opencode.json)" "true" "$(test -f "$CACHE/deepinfra@opencode.json" && echo true)"

reset_cache
uenv STUB_KEY=FAKE-PI-KEY-1111 AI_USAGE_HARNESS=pi "$AIU" refresh deepinfra
check "harness pi: usa a chave do auth.json do pi" "auth-ok" "$(tail -n1 "$STUB_AUTH")"
check "harness pi: cache por conta (deepinfra@pi.json)" "true" "$(test -f "$CACHE/deepinfra@pi.json" && echo true)"

reset_cache
uenv STUB_KEY="$KEY" DEEPINFRA_TOKEN="$KEY" "$AIU" refresh deepinfra
check "env DEEPINFRA_TOKEN (alias do CodexBar) aceita" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 "$AIU" refresh deepinfra
check "sem harness e sem env: cai no arquivo opencode" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

echo "== deepinfra: nocred =="
reset_cache; H="$T/emptyhome" uenv "$AIU" refresh deepinfra; rc=$?
check "nocred sai 0" 0 "$rc"
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/deepinfra.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred segmento vazio" "" "$(H="$T/emptyhome" uenv "$AIU" get deepinfra --plain)"

exit $FAILED
