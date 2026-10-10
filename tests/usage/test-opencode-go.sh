#!/usr/bin/env bash
# test-opencode-go.sh — provider opencode-go (OpenCode Go: janelas 5h/sem/mês) via ai-usage,
# com fixture real sanitizada + stub HTTP. Chaves são falsas; nenhuma aparece no cache.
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
cp "$FIX/opencode-go.json" "$STUB_BODY"
# chaves falsas: existem só em env/arquivos temporários; nunca devem aparecer no cache
K_ENV="ocgo-FAKE-env-0001"; K_PI="ocgo-FAKE-pi-0002"; K_OC="ocgo-FAKE-oc-0003"; K_ZEN="oczen-FAKE-0004"

# stub HTTP: valida URL e o header Authorization (stdin) contra STUB_EXPECT; não registra headers
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
hdr=$(cat)
echo x >>"$STUB_COUNT"
[ "$1" = "https://opencode.ai/zen/go/v1/usage" ] || exit 22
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
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
check "refresh ok" "true" "$(jq -r .ok "$CACHE/opencode-go.json")"
check "1 chamada HTTP" 1 "$(calls)"
check "schema v1" \
  '{"v":1,"provider":"opencode-go","source":"active","fetched_at":1791597600,"ok":true,"error":null,"plan":null}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error,plan}' "$CACHE/opencode-go.json")"
check "janelas: rolling→5h, weekly→sem, monthly→mês; restante = 100 - percent" \
  '[{"label":"5h","remaining_pct":95,"resets_at":1791606201,"window_s":18000},{"label":"sem","remaining_pct":90,"resets_at":1791763200,"window_s":604800},{"label":"mês","remaining_pct":93,"resets_at":1793126862,"window_s":2592000}]' \
  "$(jq -c .windows "$CACHE/opencode-go.json")"
check "sem saldo" "null" "$(jq -c .balance "$CACHE/opencode-go.json")"
check "get plain" "⏳ 5h 5% ↻2h23 · sem 10% ↻1d22h · mês 7% ↻17d16h" \
  "$(iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" "$AIU" get opencode-go --plain)"
check "get não refaz a chamada (cache fresco)" 1 "$(calls)"
check "chaves falsas fora do cache" "" \
  "$(grep -rl -e "$K_ENV" -e "$K_PI" -e "$K_OC" -e "$K_ZEN" "$CACHE" 2>/dev/null || true)"

echo "== edge: percent fracionário, acima de 100 e janela ausente =="
reset_cache
printf '%s' '{"usage":{"rolling":{"status":"ok","percent":120,"resetsAt":"2026-10-10T04:23:21.000Z"},"weekly":{"status":"ok","percent":33.4,"resetsAt":"2026-10-12T00:00:00.000Z"}}}' >"$STUB_BODY"
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
check "clamp (120% → 0 restante), arredondamento (66.6 → 67), mês omitido" \
  '[{"label":"5h","remaining_pct":0,"resets_at":1791606201,"window_s":18000},{"label":"sem","remaining_pct":67,"resets_at":1791763200,"window_s":604800}]' \
  "$(jq -c .windows "$CACHE/opencode-go.json")"

echo "== edge: resposta sem usage =="
reset_cache; cp "$FIX/opencode-go.json" "$STUB_BODY"
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
printf '%s' '{"error":"unexpected"}' >"$STUB_BODY"
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
check "sem usage: ok:false parse e mantém janelas anteriores" "false parse 95" \
  "$(jq -r '[.ok, .error, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/opencode-go.json")"

echo "== erro HTTP =="
reset_cache; cp "$FIX/opencode-go.json" "$STUB_BODY"
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
iso "$EMPTY" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" STUB_FAIL=1 "$AIU" refresh opencode-go
check "erro HTTP grava ok:false http e mantém janelas anteriores" "false http 95" \
  "$(jq -r '[.ok, .error, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/opencode-go.json")"

echo "== credencial: ordem e conta (provider_account) =="
CREDS="$T/creds"; mkdir -p "$CREDS/.pi/agent" "$CREDS/.local/share/opencode"
printf '{"opencode-go":{"type":"api_key","key":"%s"}}' "$K_PI" >"$CREDS/.pi/agent/auth.json"
printf '{"opencode-go":{"type":"api","key":"%s"}}' "$K_OC" >"$CREDS/.local/share/opencode/auth.json"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=pi OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_PI" "$AIU" refresh opencode-go
check "harness pi: auth.json do pi antes do env (cache opencode-go@pi)" "true" "$(jq -r .ok "$CACHE/opencode-go@pi.json")"
reset_cache
iso "$CREDS" AI_USAGE_HARNESS=opencode OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_OC" "$AIU" refresh opencode-go
check "harness opencode: auth.json do opencode antes do env (cache opencode-go@opencode)" "true" "$(jq -r .ok "$CACHE/opencode-go@opencode.json")"
reset_cache
iso "$CREDS" OPENCODE_GO_API_KEY="$K_ENV" STUB_EXPECT="$K_ENV" "$AIU" refresh opencode-go
check "sem harness: env antes dos arquivos (cache opencode-go)" "true" "$(jq -r .ok "$CACHE/opencode-go.json")"
reset_cache
iso "$CREDS" STUB_EXPECT="$K_PI" "$AIU" refresh opencode-go
check "sem harness e sem env: cai no auth.json do pi (cache opencode-go@pi)" "true" "$(jq -r .ok "$CACHE/opencode-go@pi.json")"

echo "== regressão: chave Zen (opencode) nunca substitui a do Go =="
ZEN="$T/zen"; mkdir -p "$ZEN/.local/share/opencode"
printf '{"opencode":{"type":"api","key":"%s"}}' "$K_ZEN" >"$ZEN/.local/share/opencode/auth.json"
reset_cache
iso "$ZEN" OPENCODE_API_KEY="$K_ZEN" STUB_EXPECT="$K_ZEN" "$AIU" refresh opencode-go
check "só chave Zen (env/arquivo opencode): nocred" "false nocred" \
  "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/opencode-go.json")"
check "nenhuma chamada HTTP com a chave Zen" 0 "$(calls)"

echo "== sem credencial (exit 3 / nocred) =="
reset_cache
# shellcheck disable=SC2016  # o corpo do bash -c expande $1 no filho, de propósito
rc=$(env -i PATH="$PATH" HOME="$EMPTY" bash -c '. "$1/lib/common.sh"; . "$1/providers/opencode-go.sh"; provider_fetch >/dev/null 2>&1; echo $?' _ "$ROOT")
check "provider_fetch sem credencial sai com 3" "3" "$rc"
iso "$EMPTY" "$AIU" refresh opencode-go
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/opencode-go.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
check "nocred: get plain vazio" "" "$(iso "$EMPTY" "$AIU" get opencode-go --plain)"

exit $FAILED
