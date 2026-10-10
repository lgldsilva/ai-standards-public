#!/usr/bin/env bash
# test-openrouter.sh — provider openrouter (saldo USD: /credits, fallback /key) via ai-usage,
# com stub HTTP por URL e fixtures. Standalone: rodado por tests/test-usage.sh.
# Chaves são falsas; ambiente real é isolado (env -i).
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
KEY="FAKE-OPENROUTER-KEY-0000"

# stub HTTP por URL: registra URL e se o Authorization chegou com STUB_KEY (nunca o valor).
# STUB_FAIL=1 falha tudo; STUB_CREDITS_FAIL=1 falha só /credits (simula chave sem acesso).
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo "$1" >>"$STUB_URLS"
hdr=$(cat)
if [ "$hdr" = "Authorization: Bearer $STUB_KEY" ]; then echo auth-ok >>"$STUB_AUTH"; else echo auth-bad >>"$STUB_AUTH"; fi
[ "${STUB_FAIL:-}" = 1 ] && exit 22
case "$1" in
  https://openrouter.ai/api/v1/credits)
    [ "${STUB_CREDITS_FAIL:-}" = 1 ] && exit 22
    cat "$STUB_CREDITS" ;;
  https://openrouter.ai/api/v1/key) cat "$STUB_KEYBODY" ;;
  *) exit 22 ;;
esac
STUB
chmod +x "$T/http"
export STUB_URLS="$T/urls" STUB_AUTH="$T/auth" STUB_CREDITS="$FIX/openrouter.json" STUB_KEYBODY="$FIX/openrouter-key-unlimited.json"
calls() { [ -f "$STUB_URLS" ] && wc -l <"$STUB_URLS" | tr -d ' ' || echo 0; }
reset_cache() { rm -rf "$CACHE" "$STUB_URLS" "$STUB_AUTH"; }

# ambiente isolado: só o que está aqui chega ao ai-usage; args extras (VAR=val) sobrescrevem
uenv() {
  env -i PATH="$PATH" HOME="${H:-$T/home}" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 \
    STUB_URLS="$STUB_URLS" STUB_AUTH="$STUB_AUTH" STUB_CREDITS="$STUB_CREDITS" \
    STUB_KEYBODY="$STUB_KEYBODY" STUB_KEY="$KEY" STUB_FAIL="${STUB_FAIL:-}" \
    STUB_CREDITS_FAIL="${STUB_CREDITS_FAIL:-}" "$@"
}
mkdir -p "$T/home"

echo "== openrouter: /credits (fixture real, total_credits - total_usage) =="
reset_cache
uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter; rc=$?
check "refresh sai 0" 0 "$rc"
check "só /credits quando ele funciona (1 chamada)" 1 "$(calls)"
check "endpoint /api/v1/credits" "https://openrouter.ai/api/v1/credits" "$(head -n1 "$STUB_URLS")"
check "Authorization enviado (via stdin)" "auth-ok" "$(cat "$STUB_AUTH")"
check "cache ok/provider/source" "true openrouter active" \
  "$(jq -r '[.ok, .provider, .source] | join(" ")' "$CACHE/openrouter.json")"
check "schema v1 (campos)" '{"v":1,"provider":"openrouter","source":"active","fetched_at":1800000000,"ok":true,"error":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error}' "$CACHE/openrouter.json")"
check "saldo = 25 - 11.547125018 (USD, 6 casas)" "true USD" \
  "$(jq -r '[(.balance.amount == 13.452875), .balance.currency] | join(" ")' "$CACHE/openrouter.json")"
check "sem janelas e sem plano" "0 null" "$(jq -r '[(.windows | length), .plan] | map(tostring) | join(" ")' "$CACHE/openrouter.json")"
check "get --plain segmento" '💰 $13.45' "$(uenv "$AIU" get openrouter --plain)"
check "get não refaz a chamada (cache fresco)" 1 "$(calls)"
check "dir do cache 0700" "drwx------" "$(ls -ld "$CACHE" | cut -c1-10)"
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/openrouter.json" | cut -c1-10)"
if grep -rq -- "$KEY" "$CACHE"; then fail "chave encontrada no cache"; else pass "chave fora do cache"; fi

echo "== openrouter: fallback /key com limite (credits sem acesso) =="
reset_cache; STUB_CREDITS_FAIL=1 STUB_KEYBODY="$FIX/openrouter-key-limit.json" uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
check "tenta /credits e cai em /key (2 chamadas, nessa ordem)" \
  "https://openrouter.ai/api/v1/credits|https://openrouter.ai/api/v1/key" \
  "$(paste -sd'|' "$STUB_URLS")"
check "limite: saldo = limit_remaining 12.5" "true USD" \
  "$(jq -r '[(.balance.amount == 12.5), .balance.currency] | join(" ")' "$CACHE/openrouter.json")"
check "limite: segmento" '💰 $12.50' "$(uenv "$AIU" get openrouter --plain)"

echo "== openrouter: edge chave ilimitada sem /credits =="
reset_cache; STUB_CREDITS_FAIL=1 STUB_KEYBODY="$FIX/openrouter-key-unlimited.json" uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
check "ilimitada sem /credits: ok com balance null" "true null" \
  "$(jq -r '[.ok, .balance] | map(tostring) | join(" ")' "$CACHE/openrouter.json")"
check "ilimitada sem /credits: plano e janelas null/vazias" "null 0" \
  "$(jq -r '[.plan, (.windows | length)] | map(tostring) | join(" ")' "$CACHE/openrouter.json")"
check "ilimitada sem /credits: segmento vazio" "" "$(uenv "$AIU" get openrouter --plain)"

echo "== openrouter: erro HTTP (credits e key falham) =="
reset_cache; uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
STUB_FAIL=1 uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
check "erro HTTP grava ok:false http e mantém saldo anterior" "false http true" \
  "$(jq -r '[.ok, .error, (.balance.amount == 13.452875)] | map(tostring) | join(" ")' "$CACHE/openrouter.json")"

echo "== openrouter: ordem de credenciais =="
mkdir -p "$T/home/.pi/agent" "$T/home/.local/share/opencode"
printf '%s' '{"openrouter":{"type":"api_key","key":"FAKE-PI-OR-1111"}}' >"$T/home/.pi/agent/auth.json"
printf '%s' '{"openrouter":{"type":"api_key","key":"FAKE-OC-OR-2222"}}' >"$T/home/.local/share/opencode/auth.json"

reset_cache
uenv STUB_KEY=FAKE-PI-OR-1111 AI_USAGE_HARNESS=pi "$AIU" refresh openrouter
check "harness pi usa ~/.pi/agent/auth.json" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-OC-OR-2222 AI_USAGE_HARNESS=opencode "$AIU" refresh openrouter
check "harness opencode usa ~/.local/share/opencode/auth.json" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv AI_USAGE_HARNESS=opencode STUB_KEY=FAKE-OC-OR-2222 OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
check "harness opencode: arquivo do harness vence a env" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv OPENROUTER_API_KEY="$KEY" "$AIU" refresh openrouter
check "sem harness: env vence os arquivos" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

reset_cache
uenv STUB_KEY=FAKE-PI-OR-1111 "$AIU" refresh openrouter
check "sem env e sem harness: cai no arquivo pi" "auth-ok" "$(tail -n1 "$STUB_AUTH")"

echo "== openrouter: nocred =="
reset_cache; H="$T/emptyhome" uenv "$AIU" refresh openrouter; rc=$?
check "nocred sai 0" 0 "$rc"
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/openrouter.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred segmento vazio" "" "$(H="$T/emptyhome" uenv "$AIU" get openrouter --plain)"

exit $FAILED
