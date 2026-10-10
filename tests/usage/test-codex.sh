#!/usr/bin/env bash
# test-codex.sh — provider codex: rollout local, fallback wham (stub HTTP), headers passivos.
# Regra: local só se TODAS as janelas ainda não resetaram; senão wham; se wham falha, parcial local.
# Nunca usa credencial real: HOME e CODEX_HOME temporários, tokens falsos.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../../statusline/usage"
AIU="$ROOT/ai-usage"
LIB="$ROOT/lib"
PROV="$ROOT/providers"
FIX="$DIR/fixtures"
LOCAL="$FIX/codex-local.jsonl"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"
HOME_T="$T/home"; CODEX_T="$T/codex"; SESS="$CODEX_T/sessions"
STUB_LOG="$T/http.log"; STUB_BODY="$T/body.json"
TOKEN="TEST-CODEX-ACCESS-NOT-REAL"; ACC="acct-test-0000"; PI_TOKEN="TEST-PI-ACCESS-NOT-REAL"
mkdir -p "$HOME_T" "$CODEX_T"
# fixture local: primary reset 1791589231, secondary reset 1792023906
NOW_FRESH=1791585631   # antes dos dois resets: local completo
NOW_WHAM=1791600000    # primary já expirou, secondary ainda válido; wham (primary 1791607564) válido

# stub HTTP: registra URL e se o Authorization bate com STUB_EXPECT (nunca o valor)
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo "$1" >>"$STUB_LOG"
hdr=$(cat)
if [ -n "${STUB_EXPECT:-}" ] && printf '%s\n' "$hdr" | grep -qxF "Authorization: Bearer $STUB_EXPECT"; then
  echo token-ok >>"$STUB_LOG"
else
  echo token-mismatch >>"$STUB_LOG"
fi
[ "${STUB_FAIL:-}" = 1 ] && exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"

# ambiente isolado; NOW vem do chamador
uenv() {
  env -i PATH="$PATH" HOME="$HOME_T" CODEX_HOME="$CODEX_T" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_NO_BG=1 \
    STUB_LOG="$STUB_LOG" STUB_BODY="$STUB_BODY" STUB_FAIL="${STUB_FAIL:-}" \
    STUB_EXPECT="${STUB_EXPECT:-$TOKEN}" "$@"
}
reset_all() { rm -rf "$CACHE" "$STUB_LOG" "$SESS" "$CODEX_T/auth.json" "$HOME_T/.pi"; }
calls() { local n=0; [ -f "$STUB_LOG" ] && n=$(grep -c '^https://' "$STUB_LOG"); echo "${n:-0}"; }
cache_summary() { # [.ok, .error, plan, windows label/pct/reset]
  jq -c '[.ok, .error, .plan, [.windows[] | [.label, .remaining_pct, .resets_at]]]' "$CACHE/codex.json" 2>/dev/null
}

day_dir() { date -d "-$1 days" +%Y/%m/%d 2>/dev/null || date -v-"$1"d +%Y/%m/%d; }
put_rollout() { # dias_atras arquivo-jsonl
  local d
  d="$SESS/$(day_dir "$1")"
  mkdir -p "$d"; cat "$2" >"$d/rollout-test-$1.jsonl"
}
# rollout com duas linhas token_count: a primeira (secundária 50%) é antiga, a última é o fixture
two_lines() {
  local f="$T/two.jsonl"
  jq -c '.payload.rate_limits.secondary.used_percent = 50' "$LOCAL" >"$f"
  cat "$LOCAL" >>"$f"
  printf '%s\n' "$f"
}
stale_local() { # mesmo evento, mas com os dois resets no passado (em relação a NOW_WHAM)
  local f="$T/stale.jsonl"
  jq -c '.payload.rate_limits.primary.resets_at = 1791595000 | .payload.rate_limits.secondary.resets_at = 1791595000' "$LOCAL" >"$f"
  printf '%s\n' "$f"
}
put_auth() {
  printf '{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"id_token":"x","access_token":"%s","refresh_token":"r","account_id":"%s"},"last_refresh":"2026-10-09T00:00:00Z"}' \
    "$TOKEN" "$ACC" >"$CODEX_T/auth.json"
}
no_token_in_cache() { if grep -rqF "$TOKEN" "$CACHE" 2>/dev/null || grep -rqF "$PI_TOKEN" "$CACHE" 2>/dev/null; then echo leak; else echo clean; fi; }

echo "== unidade: codex.jq / codex.headers.jq (sem rede) =="
J_LOCAL='{"plan":"plus","windows":[{"label":"5h","remaining_pct":100,"resets_at":1791589231,"window_s":18000},{"label":"sem","remaining_pct":82,"resets_at":1792023906,"window_s":604800}]}'
J_WHAM='{"plan":"plus","windows":[{"label":"5h","remaining_pct":99,"resets_at":1791607564,"window_s":18000},{"label":"sem","remaining_pct":81,"resets_at":1792023906,"window_s":604800}]}'
J_HDR='{"windows":[{"label":"5h","remaining_pct":62,"resets_at":1791607564,"window_s":18000},{"label":"sem","remaining_pct":81,"resets_at":1792023906,"window_s":604800}]}'
check "jq local (wrapper source=local)" "$J_LOCAL" \
  "$(jq -c '{source: "local", rate_limits: .payload.rate_limits}' "$LOCAL" | jq -c -L "$LIB" --argjson now "$NOW_FRESH" -f "$PROV/codex.jq")"
check "jq wham (corpo cru)" "$J_WHAM" "$(jq -c -L "$LIB" --argjson now "$NOW_WHAM" -f "$PROV/codex.jq" "$FIX/codex-wham.json")"
check "jq headers (x-codex-*)" "$J_HDR" "$(jq -c -L "$LIB" --argjson now "$NOW_WHAM" -f "$PROV/codex.headers.jq" "$FIX/codex-headers.json")"
check "jq headers sem dado: nada" "" "$(echo '{}' | jq -c -L "$LIB" --argjson now "$NOW_WHAM" -f "$PROV/codex.headers.jq")"
check "provider_kind" "windows" "$(bash -c '. "$1"; provider_kind' _ "$PROV/codex.sh")"

echo "== caso 1: todas as janelas válidas -> local, sem HTTP =="
reset_all; NOW="$NOW_FRESH"
put_rollout 0 "$(two_lines)"
out=$(uenv "$AIU" refresh codex; echo "rc=$?")
check "refresh local rc 0" "rc=0" "$(printf '%s' "$out" | tail -n 1)"
check "0 chamadas HTTP" 0 "$(calls)"
check "cache: janelas do último evento (secundária 82, não 50)" "[true,null,\"plus\",[[\"5h\",100,1791589231],[\"sem\",82,1792023906]]]" "$(cache_summary)"
check "segmento plain" "⏳ 5h 0% ↻1h00 · sem 18% ↻5d1h" "$(uenv "$AIU" get codex --plain)"

echo "== dias: hoje+7 incluídos, 8 ignorado =="
reset_all; NOW="$NOW_FRESH"; put_rollout 7 "$LOCAL"
uenv "$AIU" refresh codex >/dev/null
check "rollout de 7 dias atrás é usado" "0" "$(calls)"
check "rollout de 7 dias: janela sem" "sem" "$(jq -r '.windows[-1].label' "$CACHE/codex.json")"
reset_all; NOW="$NOW_FRESH"; put_rollout 8 "$LOCAL"
uenv "$AIU" refresh codex >/dev/null
check "rollout de 8 dias ignorado: sem credencial" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/codex.json")"
check "rollout de 8 dias: 0 chamadas" 0 "$(calls)"

echo "== caso 2: uma janela expirada -> wham =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$LOCAL"; put_auth
cp "$FIX/codex-wham.json" "$STUB_BODY"
uenv "$AIU" refresh codex
check "1 chamada HTTP" 1 "$(calls)"
check "URL do wham" "https://chatgpt.com/backend-api/wham/usage" "$(head -n 1 "$STUB_LOG")"
check "Authorization presente e correto (sem imprimir)" "token-ok" "$(sed -n 2p "$STUB_LOG")"
check "cache: janelas do wham" "[true,null,\"plus\",[[\"5h\",99,1791607564],[\"sem\",81,1792023906]]]" "$(cache_summary)"
check "segmento plain do wham" "⏳ 5h 1% ↻2h06 · sem 19% ↻4d21h" "$(uenv "$AIU" get codex --plain)"
check "token fora do cache" "clean" "$(no_token_in_cache)"
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/codex.json" | cut -c1-10)"
check "dir do cache 0700" "drwx------" "$(ls -ld "$CACHE" | cut -c1-10)"

echo "== caso 3: uma janela expirada + wham falha -> parcial local =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$LOCAL"; put_auth
cp "$FIX/codex-wham.json" "$STUB_BODY"
STUB_FAIL=1 uenv "$AIU" refresh codex
check "tentou wham (1 chamada)" 1 "$(calls)"
check "cache ok com parcial local" "[true,null,\"plus\",[[\"5h\",100,1791589231],[\"sem\",82,1792023906]]]" "$(cache_summary)"
check "render descarta a janela 5h expirada" "⏳ sem 18% ↻4d21h" "$(uenv "$AIU" get codex --plain)"
check "token fora do cache após falha" "clean" "$(no_token_in_cache)"

echo "== wham 200 sem JSON esperado -> parcial local =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$LOCAL"; put_auth
printf '<html>blocked</html>' >"$STUB_BODY"
uenv "$AIU" refresh codex
check "tentou wham (1 chamada)" 1 "$(calls)"
check "cache ok com parcial local (não grava parse)" "[true,null,\"plus\",[[\"5h\",100,1791589231],[\"sem\",82,1792023906]]]" "$(cache_summary)"

echo "== caso 3b: wham sem credencial, local parcial -> parcial local, sem HTTP =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$LOCAL"
uenv "$AIU" refresh codex
check "sem HTTP" 0 "$(calls)"
check "cache ok com parcial local" "true" "$(jq -r .ok "$CACHE/codex.json")"
check "render sem janela expirada" "⏳ sem 18% ↻4d21h" "$(uenv "$AIU" get codex --plain)"

echo "== ambas expiradas -> wham =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$(stale_local)"; put_auth
cp "$FIX/codex-wham.json" "$STUB_BODY"
uenv "$AIU" refresh codex
check "1 chamada HTTP" 1 "$(calls)"
check "cache: janelas do wham" "[true,null,\"plus\",[[\"5h\",99,1791607564],[\"sem\",81,1792023906]]]" "$(cache_summary)"

echo "== sem local e sem credencial -> nocred =="
reset_all; NOW="$NOW_WHAM"
uenv "$AIU" refresh codex
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/codex.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
# shellcheck disable=SC2016  # o $? é do bash interno, não deste shell
check "provider_fetch sai com 3" 3 "$(uenv bash -c '. "$1"; . "$2"; provider_fetch >/dev/null 2>&1; echo $?' _ "$PROV/codex.sh" "$LIB/common.sh" | tail -n 1)"

echo "== sem local + rede falha -> erro gracioso, cache íntegro =="
reset_all; NOW="$NOW_WHAM"; put_auth
cp "$FIX/codex-wham.json" "$STUB_BODY"
STUB_FAIL=1 uenv "$AIU" refresh codex
check "erro http gravado" "false http" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/codex.json")"
check "cache é JSON válido" "ok" "$(jq -e . "$CACHE/codex.json" >/dev/null 2>&1 && echo ok)"
check "token fora do cache após falha" "clean" "$(no_token_in_cache)"

echo "== harness pi -> ~/.pi/agent/auth.json (openai-codex) =="
reset_all; NOW="$NOW_WHAM"; put_rollout 0 "$(stale_local)"
mkdir -p "$HOME_T/.pi/agent"
printf '{"openai-codex":{"type":"oauth","access":"%s","refresh":"r","expires":9999999999999,"accountId":"%s"}}' \
  "$PI_TOKEN" "$ACC" >"$HOME_T/.pi/agent/auth.json"
cp "$FIX/codex-wham.json" "$STUB_BODY"
STUB_EXPECT="$PI_TOKEN" uenv "$AIU" refresh codex --harness pi
check "pi: 1 chamada HTTP" 1 "$(calls)"
check "pi: token do pi usado" "token-ok" "$(sed -n 2p "$STUB_LOG")"
check "pi: cache ok (conta pi: codex@pi.json)" "true" "$(jq -r .ok "$CACHE/codex@pi.json")"
check "pi: token fora do cache" "clean" "$(no_token_in_cache)"

echo "== ingest passivo (headers) =="
reset_all; NOW="$NOW_WHAM"
uenv "$AIU" ingest codex <"$FIX/codex-headers.json"
check "ingest grava source passive" "passive 62" "$(jq -r '[.source, .windows[0].remaining_pct] | join(" ")' "$CACHE/codex.json")"
check "ingest janela sem" "sem 81" "$(jq -r '.windows[1] | "\(.label) \(.remaining_pct)"' "$CACHE/codex.json")"
uenv "$AIU" ingest codex <<<'{}'
check "ingest sem dado: no-op" "passive" "$(jq -r .source "$CACHE/codex.json")"

echo "== fim =="
exit "$FAILED"
