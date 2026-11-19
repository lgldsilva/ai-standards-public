#!/usr/bin/env bash
# test-zai.sh — provider zai (Z.ai GLM Coding Plan): fixture real sanitizada + stub HTTP.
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
CACHE="$T/cache"; NOW=1791597764 # instante da captura real que gerou o fixture
STUB_COUNT="$T/count"; STUB_BODY="$T/body.json"
export STUB_COUNT STUB_BODY
cp "$FIX/zai.json" "$STUB_BODY"
# chaves falsas: existem só em env/arquivos temporários; nunca devem aparecer no cache
K_ENV="zai-FAKE-env-0001"; K_PI="zai-FAKE-pi-0002"; K_OC="zai-FAKE-oc-0003"

# stub HTTP: valida URL e o header Authorization (stdin) contra STUB_EXPECT; não registra headers
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
hdr=$(cat)
echo x >>"$STUB_COUNT"
[ "$1" = "https://api.z.ai/api/monitor/usage/quota/limit" ] || exit 22
[ "$hdr" = "Authorization: Bearer ${STUB_EXPECT:-}" ] || exit 22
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
iso "$EMPTY" ZAI_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh zai
check "refresh ok" "true" "$(jq -r .ok "$CACHE/zai.json")"
check "1 chamada HTTP" 1 "$(calls)"
check "schema v1 (plan do data.level)" \
  '{"v":1,"provider":"zai","source":"active","fetched_at":1791597764,"ok":true,"error":null,"plan":"pro"}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error,plan}' "$CACHE/zai.json")"
check "janelas: curta → longa, restante = 100 - percentage" \
  '[{"label":"5h","remaining_pct":91,"resets_at":1791605138,"window_s":18000},{"label":"sem","remaining_pct":56,"resets_at":1792072128,"window_s":604800},{"label":"mcp","remaining_pct":91,"resets_at":1792461824,"window_s":2592000}]' \
  "$(jq -c .windows "$CACHE/zai.json")"
check "sem saldo" "null" "$(jq -c .balance "$CACHE/zai.json")"
check "get plain" "⏳ 5h 9% ↻2h02 · sem 44%⚠ ↻5d11h · mcp 9% ↻10d" \
  "$(iso "$EMPTY" ZAI_API_KEY="$K_ENV" "$AIU" get zai --plain)"
check "segment por payload (cache fresco, sem HTTP)" "⏳ 5h 9% ↻2h02 · sem 44%⚠ ↻5d11h · mcp 9% ↻10d" \
  "$(printf '{"provider":"zai"}' | iso "$EMPTY" ZAI_API_KEY="$K_ENV" AI_USAGE_NO_BG=1 "$AIU" segment --harness pi --plain)"
check "get/segment sem refresh extra" 1 "$(calls)"
check "chaves falsas fora do cache" "" \
  "$(grep -rl -e "$K_ENV" -e "$K_PI" -e "$K_OC" "$CACHE" 2>/dev/null || true)"

echo "== credencial: ordem =="
CREDS="$T/creds"; mkdir -p "$CREDS/.pi/agent" "$CREDS/.local/share/opencode"
printf '{"zai":{"type":"api_key","key":"%s"}}' "$K_PI" >"$CREDS/.pi/agent/auth.json"
printf '{"zai":{"type":"api","key":"%s"}}' "$K_OC" >"$CREDS/.local/share/opencode/auth.json"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=pi ZAI_API_KEY="$K_ENV" STUB_EXPECT="$K_PI" "$AIU" refresh zai
check "harness pi: auth.json do pi antes do env" "true" "$(jq -r .ok "$CACHE/zai@pi.json")"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=opencode ZAI_API_KEY="$K_ENV" STUB_EXPECT="$K_OC" "$AIU" refresh zai
check "harness opencode: auth.json do opencode antes do env" "true" "$(jq -r .ok "$CACHE/zai@opencode.json")"
reset_cache
iso "$CREDS" ZAI_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh zai
check "sem harness: env antes dos arquivos" "true" "$(jq -r .ok "$CACHE/zai.json")"
reset_cache
iso "$CREDS" STUB_EXPECT="$K_PI" "$AIU" refresh zai
check "sem harness e sem env: cai no auth.json do pi" "true" "$(jq -r .ok "$CACHE/zai@pi.json")"

echo "== sem credencial (exit 3 / nocred) =="
reset_cache
# shellcheck disable=SC2016  # o corpo do bash -c expande $1 no filho, de propósito
rc=$(env -i PATH="$PATH" HOME="$EMPTY" bash -c '. "$1/lib/common.sh"; . "$1/providers/zai.sh"; provider_fetch >/dev/null 2>&1; echo $?' _ "$ROOT")
check "provider_fetch sem credencial sai com 3" "3" "$rc"
iso "$EMPTY" "$AIU" refresh zai
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/zai.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred: get plain vazio" "" "$(iso "$EMPTY" "$AIU" get zai --plain)"

echo "== mapeamento sintético (edge cases) =="
SYN='{"code":200,"success":true,"data":{"level":null,"limits":[
 {"type":"TIME_LIMIT","unit":5,"number":1,"percentage":50,"nextResetTime":1792461824979},
 {"type":"CREDIT_LIMIT","unit":3,"number":5,"percentage":10,"nextResetTime":1791605138782},
 {"type":"TOKENS_LIMIT","unit":9,"number":1,"percentage":10,"nextResetTime":1791605138782},
 {"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":0,"nextResetTime":1791605138782},
 {"type":"TOKENS_LIMIT","unit":6,"number":1,"nextResetTime":1792072128983},
 {"type":"TOKENS_LIMIT","unit":6,"number":1,"percentage":120,"nextResetTime":"2026-10-15T13:48:48Z"}]}}'
check "CREDIT/unidade desconhecida/sem percentage ignorados; clamp; ISO; rótulo mês; plan null" \
  '{"plan":null,"windows":[{"label":"5h","remaining_pct":100,"resets_at":1791605138,"window_s":18000},{"label":"sem","remaining_pct":0,"resets_at":1792072128,"window_s":604800},{"label":"mês","remaining_pct":50,"resets_at":1792461824,"window_s":2592000}]}' \
  "$(printf '%s' "$SYN" | jq -c -L "$ROOT/lib" --argjson now "$NOW" -f "$ROOT/providers/zai.jq")"
if printf '{"code":500,"success":false}' | jq -L "$ROOT/lib" --argjson now "$NOW" -f "$ROOT/providers/zai.jq" >/dev/null 2>&1; then
  fail "resposta success=false deve falhar no jq"
else
  pass "resposta success=false deve falhar no jq"
fi

echo "== credencial inválida: retry é payload-level (Z.AI falha com 200 + success:false) =="
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
hdr=$(cat); echo x >>"$STUB_COUNT"
[ "$1" = "https://api.z.ai/api/monitor/usage/quota/limit" ] || exit 22
if [ "$hdr" = "Authorization: Bearer ${STUB_FAIL_KEY:-}" ]; then
  printf '{"code":1001,"msg":"Authentication parameter not received in Header, unable to authenticate","success":false}'
  exit 0
fi
[ "$hdr" = "Authorization: Bearer ${STUB_EXPECT:-}" ] || exit 22
cat "$STUB_BODY"
STUB
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=opencode ZAI_API_KEY="$K_ENV" \
  STUB_FAIL_KEY="$K_OC" STUB_EXPECT="$K_ENV" "$AIU" refresh zai
check "auth.json rejeitada no payload → retry usa env e grava ok" \
  "true" "$(jq -r .ok "$CACHE/zai@opencode.json")"
check "retry faz 2 chamadas HTTP" 2 "$(calls)"
check "plano vem da chave válida" "pro" "$(jq -r .plan "$CACHE/zai@opencode.json")"

echo "== credencial inválida única: falha limpa, sem loop infinito =="
ONLYOC="$T/onlyoc"; mkdir -p "$ONLYOC/.local/share/opencode"
printf '{"zai":{"type":"api","key":"%s"}}' "$K_OC" >"$ONLYOC/.local/share/opencode/auth.json"
reset_cache
iso "$ONLYOC" AI_USAGE_HARNESS=opencode STUB_FAIL_KEY="$K_OC" "$AIU" refresh zai
check "única chave, payload recusado → erro http gravado" \
  "false http" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/zai@opencode.json")"
check "uma chamada por chave candidata" 1 "$(calls)"

echo "== chave repetida em fontes diferentes: dedupe, 1 chamada =="
DUP="$T/dup"; mkdir -p "$DUP/.local/share/opencode"
printf '{"zai":{"type":"api","key":"%s"}}' "$K_ENV" >"$DUP/.local/share/opencode/auth.json"
reset_cache
iso "$DUP" AI_USAGE_HARNESS=opencode ZAI_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh zai
check "auth.json == env → uma única chamada HTTP" 1 "$(calls)"
check "cache ok" "true" "$(jq -r .ok "$CACHE/zai@opencode.json")"

exit $FAILED
