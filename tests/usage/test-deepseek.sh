#!/usr/bin/env bash
# test-deepseek.sh — provider deepseek (saldo USD/CNY) via ai-usage, com stub HTTP e fixtures.
# Standalone: rodado por tests/test-usage.sh. Chaves são falsas; ambiente real é isolado (env -i).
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
CACHE="$T/cache"; NOW=1800000000
KEY="FAKE-DEEPSEEK-KEY-0000"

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
export STUB_URLS="$T/urls" STUB_AUTH="$T/auth" STUB_BODY="$T/body.json"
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

echo "== deepseek: normalização (fixture real, USD preferido) =="
reset_cache; cp "$FIX/deepseek.json" "$STUB_BODY"
uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek; rc=$?
check "refresh sai 0" 0 "$rc"
check "1 chamada HTTP" 1 "$(calls)"
check "endpoint /user/balance" "https://api.deepseek.com/user/balance" "$(head -n1 "$STUB_URLS")"
check "Authorization enviado (via stdin)" "auth-ok" "$(cat "$STUB_AUTH")"
check "cache ok/provider/source" "true deepseek active" "$(jq -r '[.ok, .provider, .source] | join(" ")' "$CACHE/deepseek.json")"
check "schema v1 (campos)" '{"v":1,"provider":"deepseek","source":"active","fetched_at":1800000000,"ok":true,"error":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error}' "$CACHE/deepseek.json")"
check "saldo USD 5.20 normalizado" "true USD" \
  "$(jq -r '[(.balance.amount == 5.2), .balance.currency] | join(" ")' "$CACHE/deepseek.json")"
check "sem janelas e sem plano" "0 null" "$(jq -r '[(.windows | length), .plan] | map(tostring) | join(" ")' "$CACHE/deepseek.json")"
check "get --plain segmento" '💰 $5.20' "$(uenv "$AIU" get deepseek --plain)"
check "get não refaz a chamada (cache fresco)" 1 "$(calls)"
check "dir do cache 0700" "drwx------" "$(ls -ld "$CACHE" | cut -c1-10)"
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/deepseek.json" | cut -c1-10)"
if grep -rq -- "$KEY" "$CACHE"; then fail "chave encontrada no cache"; else pass "chave fora do cache"; fi

echo "== deepseek: edge CNY only (fixture) =="
reset_cache; cp "$FIX/deepseek-cny.json" "$STUB_BODY"
uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "CNY: amount/currency" "true CNY" \
  "$(jq -r '[(.balance.amount == 12.5), .balance.currency] | join(" ")' "$CACHE/deepseek.json")"
check "CNY: segmento" '💰 ¥12.50' "$(uenv "$AIU" get deepseek --plain)"

echo "== deepseek: edge USD não é o primeiro (inline) =="
reset_cache
printf '%s' '{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"3.00"},{"currency":"USD","total_balance":"7.25"}]}' >"$STUB_BODY"
uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "prefere USD mesmo fora da primeira posição" '💰 $7.25' "$(uenv "$AIU" get deepseek --plain)"

echo "== deepseek: edge sem entradas (inline) =="
reset_cache
printf '%s' '{"is_available":false,"balance_infos":[]}' >"$STUB_BODY"
uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "sem balance_infos: ok com saldo null" "true null" \
  "$(jq -r '[.ok, .balance] | map(tostring) | join(" ")' "$CACHE/deepseek.json")"
check "sem balance_infos: segmento vazio" "" "$(uenv "$AIU" get deepseek --plain)"

echo "== deepseek: erro HTTP =="
reset_cache; cp "$FIX/deepseek.json" "$STUB_BODY"
uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
STUB_FAIL=1 uenv DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "erro HTTP grava ok:false http e mantém saldo anterior" "false http true" \
  "$(jq -r '[.ok, .error, (.balance.amount == 5.2)] | map(tostring) | join(" ")' "$CACHE/deepseek.json")"

echo "== deepseek: ordem de credenciais =="
mkdir -p "$T/home/.pi/agent" "$T/home/.local/share/opencode"
printf '%s' '{"deepseek":{"type":"api_key","key":"FAKE-PI-KEY-1111"}}' >"$T/home/.pi/agent/auth.json"
printf '%s' '{"deepseek":{"type":"api_key","key":"FAKE-OC-KEY-2222"}}' >"$T/home/.local/share/opencode/auth.json"
cp "$FIX/deepseek.json" "$STUB_BODY"

reset_cache
uenv STUB_KEY=FAKE-PI-KEY-1111 AI_USAGE_HARNESS=pi "$AIU" refresh deepseek
check "harness pi usa ~/.pi/agent/auth.json" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 AI_USAGE_HARNESS=opencode "$AIU" refresh deepseek
check "harness opencode usa ~/.local/share/opencode/auth.json" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY="$KEY" DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "sem harness: env vence os arquivos" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-OC-KEY-2222 AI_USAGE_HARNESS=opencode DEEPSEEK_API_KEY="$KEY" "$AIU" refresh deepseek
check "harness opencode: arquivo do harness vence a env" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-PI-KEY-1111 "$AIU" refresh deepseek
check "sem env e sem harness: cai no arquivo pi" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

echo "== deepseek: nocred =="
reset_cache; H="$T/emptyhome" uenv "$AIU" refresh deepseek; rc=$?
check "nocred sai 0" 0 "$rc"
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/deepseek.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred segmento vazio" "" "$(H="$T/emptyhome" uenv "$AIU" get deepseek --plain)"

exit $FAILED
