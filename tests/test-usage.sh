#!/usr/bin/env bash
# test-usage.sh — núcleo do segmento de cota/saldo (statusline/usage) + tests/usage/test-*.sh.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../statusline/usage"
AIU="$ROOT/ai-usage"
LIB="$ROOT/lib"
FIX="$DIR/usage/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"; PROV="$T/prov"; mkdir -p "$PROV"
NOW=1800000000
strip() { sed 's/\x1b\[[0-9;]*m//g'; }

# stub HTTP: conta chamadas; STUB_FAIL=1 falha; nunca registra headers (token)
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo x >>"$STUB_COUNT"
cat >/dev/null
[ -n "${STUB_SLEEP:-}" ] && sleep "$STUB_SLEEP"
[ "${STUB_FAIL:-}" = 1 ] && exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"
export STUB_COUNT="$T/count" STUB_BODY="$T/body.json"
calls() { [ -f "$STUB_COUNT" ] && wc -l <"$STUB_COUNT" | tr -d ' ' || echo 0; }

# ambiente base isolado
uenv() {
  env -i PATH="$PATH" HOME="$T" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_PROVIDERS_DIR="$PROV" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" STUB_COUNT="$STUB_COUNT" STUB_BODY="$STUB_BODY" \
    STUB_FAIL="${STUB_FAIL:-}" STUB_SLEEP="${STUB_SLEEP:-}" "$@"
}
reset_cache() { rm -rf "$CACHE" "$STUB_COUNT"; }
body() { # remaining reset-epoch
  printf '{"plan":"pro","limits":[{"minutes":300,"remaining":%s,"reset":%s},{"minutes":10080,"remaining":59,"reset":%s}]}' \
    "$1" "$2" "$((NOW + 400000))" >"$STUB_BODY"
}

echo "== norm.jq =="
nj() { jq -nr -L "$LIB" "include \"norm\"; $1"; }
check "to_epoch segundos" 1800000000 "$(nj '1800000000 | to_epoch')"
check "to_epoch ms" 1800000000 "$(nj '1800000000123 | to_epoch')"
check "to_epoch string numérica" 1800000000 "$(nj '"1800000000" | to_epoch')"
check "to_epoch ISO Z" 1800000000 "$(nj '"2027-01-15T08:00:00Z" | to_epoch')"
check "to_epoch ISO frações" 1800000000 "$(nj '"2027-01-15T08:00:00.123456Z" | to_epoch')"
check "to_epoch offset +03:00" 1800000000 "$(nj '"2027-01-15T11:00:00+03:00" | to_epoch')"
check "to_epoch offset -0300 com frações" 1800000000 "$(nj '"2027-01-15T05:00:00.5-0300" | to_epoch')"
check "to_epoch null/lixo" "null null" "$(nj '[(null | to_epoch), ("abc" | to_epoch)] | map(tostring) | join(" ")')"
check "labels" "5h dia sem mês mês 2h 3d" "$(nj '[300,1440,10080,43200,"monthly",120,4320] | map(label_from_minutes) | join(" ")')"
check "clamp_pct" "0 100 77" "$(nj '[-5, 130, 76.6] | map(clamp_pct) | join(" ")')"
check "window()" '{"label":"5h","remaining_pct":77,"resets_at":1800000000}' "$(nj 'window("5h"; "77"; 1800000000000) | tojson')"

echo "== resolver =="
for i in zai kimi deepseek openrouter claude codex copilot xai cursor; do : >"$PROV/$i.sh"; done
res() { # harness payload [VAR=val...]
  local h=$1 p=$2; shift 2
  printf '%s' "$p" | uenv "$@" "$AIU" resolve --harness "$h"
}
check "claude default" claude "$(res claude '{}')"
check "grok default" xai "$(res grok '{}')"
check "kimi default" kimi "$(res kimi '{}')"
check "copilot default" copilot "$(res copilot '{}')"
check "cursor default" cursor "$(res cursor '{}')"
check "codex default" codex "$(res codex '{}')"
check "qwen/antigravity/pi/opencode/gemini sem default" "" "$(for h in qwen antigravity pi opencode gemini; do res $h '{}'; done)"
check "alias zai-coding-plan" zai "$(res pi '{"model":{"provider":"zai-coding-plan"}}')"
check "alias kimi-for-coding (providerID)" kimi "$(res opencode '{"providerID":"kimi-for-coding"}')"
check "alias anthropic" claude "$(res pi '{"provider":"anthropic"}')"
check "alias github-copilot" copilot "$(res pi '{"provider":"github-copilot"}')"
check "alias openai-codex oauth" codex "$(res pi '{"provider":"openai-codex","auth":"oauth"}')"
check "alias openai-codex sem auth" codex "$(res pi '{"provider":"openai-codex"}')"
check "openai api_key -> nada" "" "$(res pi '{"provider":"openai","auth":"api_key"}')"
check "prefixo provider/model" openrouter "$(res pi '{"model":{"id":"openrouter/anthropic/claude-x"}}')"
check "prefixo desconhecido ignorado" claude "$(res claude '{"model":{"id":"foo/bar"}}')"
check "model.base_url api.z.ai" zai "$(res pi '{"model":{"base_url":"https://api.z.ai/api/paas/v4"}}')"
check "model.baseUrl moonshot" kimi "$(res pi '{"model":{"baseUrl":"https://api.moonshot.cn/v1"}}')"
check "ANTHROPIC_BASE_URL z.ai" zai "$(res claude '{}' ANTHROPIC_BASE_URL=https://api.z.ai/api/anthropic)"
check "ANTHROPIC_BASE_URL anthropic" claude "$(res claude '{}' ANTHROPIC_BASE_URL=https://api.anthropic.com)"
check "OPENAI_BASE_URL deepseek" deepseek "$(res codex '{}' OPENAI_BASE_URL=https://api.deepseek.com/v1)"
check "override env" deepseek "$(res claude '{}' AI_STATUSLINE_USAGE_PROVIDER=deepseek)"
check "override off" "" "$(res claude '{}' AI_STATUSLINE_USAGE_PROVIDER=off)"
check "provider desconhecido -> nada" "" "$(res pi '{"provider":"ollama"}')"
check "host desconhecido -> nada" "" "$(res claude '{}' ANTHROPIC_BASE_URL=http://localhost:4000)"
check "provider não implementado -> nada" "" "$(printf '{}' | env -i PATH="$PATH" HOME="$T" AI_USAGE_PROVIDERS_STRICT=1 AI_USAGE_PROVIDERS_DIR="$T/vazio" "$AIU" resolve --harness claude)"
cp "$FIX/providers/dummy."* "$PROV/"
check "dummy via AI_USAGE_PROVIDERS_DIR" dummy "$(res pi '{"provider":"dummy"}' AI_STATUSLINE_USAGE_PROVIDER=dummy)"
# providers reais do repo (sem AI_USAGE_PROVIDERS_DIR): o resolver só emite ids com providers/<id>.sh
resr() { # harness payload
  local h=$1 p=$2
  printf '%s' "$p" | env -i PATH="$PATH" HOME="$T" "$AIU" resolve --harness "$h"
}
check "opencode-go por id (pi)" opencode-go "$(resr pi '{"provider":"opencode-go"}')"
check "opencode-go por id (opencode)" opencode-go "$(resr opencode '{"provider":"opencode-go"}')"
check "ollama-cloud por id" ollama-cloud "$(resr pi '{"provider":"ollama-cloud"}')"
check "ollama-cloud por host base_url ollama.com" ollama-cloud "$(resr pi '{"model":{"base_url":"https://ollama.com/v1"}}')"
check "deepinfra por id" deepinfra "$(resr pi '{"provider":"deepinfra"}')"
check "deepinfra por host api.deepinfra.com" deepinfra "$(resr pi '{"model":{"base_url":"https://api.deepinfra.com/v1/openai"}}')"
check "neuralwatt por id" neuralwatt "$(resr pi '{"provider":"neuralwatt"}')"
check "neuralwatt por host api.neuralwatt.com" neuralwatt "$(resr pi '{"model":{"base_url":"https://api.neuralwatt.com/v1"}}')"
check "opencode (Zen) com base opencode.ai/zen/v1 -> nada" "" "$(resr opencode '{"provider":"opencode","model":{"base_url":"https://opencode.ai/zen/v1"}}')"
check "host opencode.ai sem adapter -> nada" "" "$(resr opencode '{"model":{"base_url":"https://opencode.ai/zen/v1"}}')"
check "ollama local com base owner.com.br:11434 -> nada" "" "$(resr pi '{"provider":"ollama","model":{"base_url":"http://ollama.example.com:11434/v1"}}')"

echo "== native =="
seg() { # payload [VAR=val...]
  local p=$1; shift
  printf '%s' "$p" | uenv "$@" "$AIU" segment --harness claude --plain
}
# payload montado fora de $(...) : bash 3.2 estraga \" aninhado em "$(...)" com chaves
RL_P="{\"rate_limits\":{\"five_hour\":{\"used_percentage\":23,\"resets_at\":$((NOW + 7980))},\"seven_day\":{\"used_percentage\":41,\"resets_at\":$((NOW + 300000))}}}"
check "Claude rate_limits used 23 -> 5h 77%" "⏳ 5h 77% ↻2h13 · sem 59%" "$(seg "$RL_P")"
check "Claude cor verde por padrão" "1" "$(printf '%s' "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":23}}}" | uenv "$AIU" segment --harness claude | grep -c $'\033\\[38;5;121m')"
check "Claude <20% vermelho" "1" "$(printf '%s' '{"rate_limits":{"five_hour":{"used_percentage":90}}}' | uenv "$AIU" segment | grep -c $'\033\\[38;5;203m')"
check "Claude 60% restante âmbar<50" "1" "$(printf '%s' '{"rate_limits":{"five_hour":{"used_percentage":60}}}' | uenv "$AIU" segment | grep -c $'\033\\[38;5;215m')"
out=$(seg "{\"plan_tier\":\"pro\",\"email\":\"segredo@example.com\",\"quota\":{\"weekly_requests\":{\"remaining_fraction\":0.42,\"reset_in_seconds\":7200},\"gemini-pro\":{\"remaining_fraction\":0.9,\"reset_time\":\"2027-01-15T10:00:00.000Z\"}}}")
check "Antigravity quota" "⏳ sem 42% ↻2h00 · gemini-p 90%" "$out"
case "$out" in *segredo*|*@*) fail "email vazou" ;; *) pass "email nunca impresso" ;; esac
RL_P="{\"rate_limits\":{\"five_hour\":{\"used_percentage\":23,\"resets_at\":$((NOW - 10))},\"seven_day\":{\"used_percentage\":41}}}"
check "janela passada descartada (nativa)" "⏳ sem 59%" "$(seg "$RL_P")"
check "nada para payload sem dado" "" "$(seg '{"model":{"id":"x"}}')"

echo "== cache / refresh =="
PL='{"provider":"dummy"}'
dseg() { printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy DUMMY_API_KEY=SECRET-TOKEN-123 AI_USAGE_BG_SYNC="${BGSYNC:-1}" "$@" "$AIU" segment --harness pi --plain; }
reset_cache; body 77 $((NOW + 7980))
check "primeiro segment faz refresh e renderiza" "⏳ 5h 77% ↻2h13 · sem 59%" "$(dseg)"
check "1 chamada HTTP" 1 "$(calls)"
check "cache fresco: sem novo refresh" 1 "$( dseg >/dev/null; calls)"
perm=$(ls -ld "$CACHE" | cut -c1-10); check "dir do cache 0700" "drwx------" "$perm"
perm=$(ls -l "$CACHE/dummy.json" | cut -c1-10); check "arquivo do cache 0600" "-rw-------" "$perm"
if grep -rq "SECRET-TOKEN-123" "$CACHE"; then fail "token encontrado no cache"; else pass "token fora do cache"; fi
check "schema v1" '{"v":1,"provider":"dummy","source":"active","fetched_at":1800000000,"ok":true,"error":null,"plan":"pro"}' \
  "$(jq -c '{v,provider,source,fetched_at,ok,error,plan}' "$CACHE/dummy.json")"
check "get --json" dummy "$(uenv DUMMY_API_KEY=k "$AIU" get dummy --json | jq -r .provider)"
check "get sem --json = segmento" "⏳ 5h 77% ↻2h13 · sem 59%" "$(uenv DUMMY_API_KEY=k "$AIU" get dummy --plain)"

echo "-- stale + lock"
NOW=$((NOW + 130)) # janelas vencidas (TTL 120)
body 70 $((NOW + 7980))
mkdir -p "$CACHE/dummy.lock"; echo "$NOW" >"$CACHE/dummy.lock/epoch"
c0=$(calls); dseg >/dev/null
check "lock fresco: não dispara refresh" "$c0" "$(calls)"
rm -rf "$CACHE/dummy.lock"
dseg >/dev/null
check "stale sem lock: exatamente 1 refresh" "$((c0 + 1))" "$(calls)"
check "lock liberado" "no" "$([ -d "$CACHE/dummy.lock" ] && echo yes || echo no)"
mkdir -p "$CACHE/dummy.lock"; echo "$((NOW - 100))" >"$CACHE/dummy.lock/epoch"
NOW=$((NOW + 130)); body 65 $((NOW + 7980)); c0=$(calls); dseg >/dev/null
check "lock velho (>60s) é roubado" "$((c0 + 1))" "$(calls)"
check "TTL por env" "$(calls)" "$( AI_USAGE_TTL_WINDOWS=9999 dseg >/dev/null; calls)"

echo "-- erro / backoff / dado antigo"
NOW=$((NOW + 130)); c0=$(calls)
out=$(STUB_FAIL=1 dseg)
check "erro HTTP mantém último dado com ~" "⏳ 5h 65% ↻2h10 · sem 59%~" "$out"
check "cache registra erro" "false http" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/dummy.json")"
NOW=$((NOW + 100)); STUB_FAIL=1 dseg >/dev/null
check "backoff de erro: sem nova chamada em 100s" "$((c0 + 1))" "$(calls)"
NOW=$((NOW + 250)); body 50 $((NOW + 3000)); dseg >/dev/null
check "após backoff tenta de novo e recupera" "true" "$(jq -r .ok "$CACHE/dummy.json")"
check "recuperado sem ~" "⏳ 5h 50% ↻50m · sem 59%" "$(dseg)"

echo "-- nocred"
reset_cache; body 77 $((NOW + 7980))
out=$(printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_BG_SYNC=1 "$AIU" segment --plain)
check "sem credencial: segmento vazio" "" "$out"
check "nocred gravado" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/dummy.json")"
check "nocred sem chamar HTTP" 0 "$(calls)"
printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_BG_SYNC=1 "$AIU" segment >/dev/null
check "nocred respeita backoff (sem novo refresh)" "false nocred" "$(jq -r '[.ok, .error] | join(" ")' "$CACHE/dummy.json")"

echo "-- ingest passivo"
reset_cache
echo '{"x-dummy-remaining":"40","x-dummy-reset":"'$((NOW + 3600 * 3))'"}' | uenv "$AIU" ingest dummy
check "ingest grava source passive" "passive 40" "$(jq -r '[.source, .windows[0].remaining_pct] | join(" ")' "$CACHE/dummy.json")"
check "ingest segmento" "⏳ 5h 40% ↻3h00" "$(printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_NO_BG=1 "$AIU" segment --plain)"
echo '{}' | uenv "$AIU" ingest dummy; check "ingest sem dado: no-op" "passive" "$(jq -r .source "$CACHE/dummy.json")"
echo '{"a":1}' | uenv "$AIU" ingest naoexiste; check "ingest provider desconhecido: no-op" "ok" "$([ ! -e "$CACHE/naoexiste.json" ] && echo ok)"

echo "-- render"
reset_cache; mkdir -p "$CACHE"
printf '{"v":1,"provider":"dummy","source":"active","fetched_at":%s,"ok":true,"error":null,"plan":null,"windows":[{"label":"5h","remaining_pct":10,"resets_at":%s},{"label":"sem","remaining_pct":30,"resets_at":%s}],"balance":{"amount":12.3,"currency":"USD"}}' \
  "$NOW" "$((NOW - 5))" "$((NOW + 3 * 86400))" >"$CACHE/dummy.json"
chmod 600 "$CACHE/dummy.json"
sg() { printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_NO_BG=1 "$AIU" segment "$@"; }
check "janela passada descartada + saldo" "⏳ sem 30% ↻3d 💰 \$12.30" "$(sg --plain | strip)"
check "plain sem ANSI" "0" "$(sg --plain | grep -c $'\033')"
check "colorido tem ANSI (âmbar <50)" "1" "$(sg | grep -c $'\033\\[38;5;215m')"
for cur in "CNY:¥12.30" "EUR:12.30 EUR"; do
  sed -i.bak "s/\"currency\":\"[A-Z]*\"/\"currency\":\"${cur%%:*}\"/" "$CACHE/dummy.json"
  check "moeda ${cur%%:*}" "💰 ${cur#*:}" "$(sg --plain | sed 's/.*\(💰.*\)/\1/')"
done
printf '{"v":1,"provider":"dummy","source":"active","fetched_at":%s,"ok":true,"error":null,"plan":null,"windows":[],"balance":{"amount":0.5,"currency":"USD"}}' "$NOW" >"$CACHE/dummy.json"
check "só saldo" "💰 \$0.50" "$(sg --plain)"
printf '{"v":1,"provider":"dummy","fetched_at":%s,"ok":false,"error":"nocred","windows":[],"balance":null}' "$NOW" >"$CACHE/dummy.json"
check "erro sem dado: vazio" "" "$(sg --plain)"

echo "-- timing (cache quente)"
reset_cache; mkdir -p "$CACHE"
body 77 $((NOW + 7980)); dseg >/dev/null
PAY='{"model":{"id":"x"},"provider":"dummy"}'
t_ns() { date +%s%N; }
if [[ "$(t_ns)" =~ ^[0-9]{16,}$ ]]; then
  s=$(t_ns); for _ in 1 2 3 4 5 6 7 8 9 10; do printf '%s' "$PAY" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_NO_BG=1 "$AIU" segment >/dev/null; done; e=$(t_ns)
  ms=$(( (e - s) / 10000000 ))
else
  s=$(date +%s); for _ in 1 2 3 4 5 6 7 8 9 10; do printf '%s' "$PAY" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_NO_BG=1 "$AIU" segment >/dev/null; done; e=$(date +%s)
  ms=$(( (e - s) * 100 ))
fi
if [ "$ms" -lt 250 ]; then pass "segment com cache quente: ${ms} ms/chamada (< 250)"; else fail "segment lento: ${ms} ms"; fi


echo "-- sanitização (ESC/controles)"
reset_cache; mkdir -p "$CACHE"
printf '{"v":1,"provider":"dummy","source":"active","fetched_at":%s,"ok":true,"error":null,"plan":null,"windows":[{"label":"5\\u001b[2Jh\\u0007x","remaining_pct":50,"resets_at":null}],"balance":{"amount":1,"currency":"x\\u001b[2Jy"}}' "$NOW" >"$CACHE/dummy.json"
out=$(sg --plain)
check "plain: sem ESC/BEL com label e moeda hostis" "0" "$(printf '%s' "$out" | LC_ALL=C grep -c $'[\033\007]')"
check "moeda inválida omitida; label saneado e cortado em 8" "⏳ 5[2Jhx 50% 💰 1.00" "$out"
out=$(sg)
check "colorido: só as sequências de cor próprias (sem \\e[2J)" "0" "$(printf '%s' "$out" | grep -c $'\033\\[2J')"
out=$(printf '%s' '{"rate_limits":{"five_hour":{"used_percentage":10}},"plan_tier":"p\u001b[2Jx"}' | uenv "$AIU" segment --plain)
check "nativo: sem ESC" "0" "$(printf '%s' "$out" | LC_ALL=C grep -c $'\033')"
out=$(printf '%s' '{"quota":{"we\u001b[2Jek\u001b[0mly":{"remaining_fraction":0.4},"a\u001b[2Jbcdefghijkl":{"remaining_fraction":0.5}}}' | uenv "$AIU" segment --plain)
check "antigravity: key_label sem ESC" "0" "$(printf '%s' "$out" | LC_ALL=C grep -c $'\033')"
check "norm window(): label saneado/cortado" '"5[2Jh123"' "$(nj 'window("5\u001b[2Jh\u0007123456"; 50; null) | .label | tojson')"

echo "-- dado preservado velho (AI_USAGE_MAX_STALE)"
reset_cache; mkdir -p "$CACHE"
mkcache() { # fetched_at data_at ok
  printf '{"v":1,"provider":"dummy","source":"active","fetched_at":%s,"data_at":%s,"ok":%s,"error":"http","plan":null,"windows":[{"label":"5h","remaining_pct":40,"resets_at":null}],"balance":null}' \
    "$1" "$2" "$3" >"$CACHE/dummy.json"
}
mkcache "$NOW" "$((NOW - 600))" false
check "erro com dado de 10 min: mostra com ~" "⏳ 5h 40%~" "$(sg --plain)"
mkcache "$NOW" "$((NOW - 4000))" false
check "erro com dado > 3600 s: nada" "" "$(sg --plain)"
check "AI_USAGE_MAX_STALE ajustável" "⏳ 5h 40%~" "$(printf '%s' "$PL" | uenv AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_NO_BG=1 AI_USAGE_MAX_STALE=9000 "$AIU" segment --plain)"
reset_cache; body 77 $((NOW + 7980)); dseg >/dev/null
d0=$(jq -r .data_at "$CACHE/dummy.json")
NOW=$((NOW + 500)); STUB_FAIL=1 dseg >/dev/null
check "erro preserva data_at, avança fetched_at" "$d0 $NOW false" "$(jq -r '[.data_at, .fetched_at, .ok] | join(" ")' "$CACHE/dummy.json")"
NOW=$((NOW - 500))

echo "-- locks concorrentes"
reset_cache; body 77 $((NOW + 7980))
for _ in 1 2 3 4 5 6 7 8 9 10; do
  printf '%s' "$PL" | uenv STUB_SLEEP=0.3 AI_STATUSLINE_USAGE_PROVIDER=dummy DUMMY_API_KEY=k AI_USAGE_BG_SYNC=1 "$AIU" segment --harness pi --plain >/dev/null &
done
wait
check "10 segments concorrentes em cache vazio: 1 fetch" 1 "$(calls)"
check "lock liberado ao fim" "no" "$([ -d "$CACHE/dummy.lock" ] && echo yes || echo no)"
reset_cache; body 77 $((NOW + 7980)); mkdir -p "$CACHE/dummy.lock"; echo "$((NOW - 500))" >"$CACHE/dummy.lock/epoch"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  printf '%s' "$PL" | uenv STUB_SLEEP=0.3 AI_STATUSLINE_USAGE_PROVIDER=dummy DUMMY_API_KEY=k AI_USAGE_BG_SYNC=1 "$AIU" segment --harness pi --plain >/dev/null &
done
wait
check "10 segments sobre lock VELHO: takeover race-safe, 1 fetch" 1 "$(calls)"
check "sem restos de lock.old" "0" "$(find "$CACHE" -name "*lock.old*" | wc -l | tr -d " ")"
# re-checagem sob o lock: refresh em bg com cache já fresco não busca
c0=$(calls); uenv AI_USAGE_BG=1 AI_STATUSLINE_USAGE_PROVIDER=dummy DUMMY_API_KEY=k "$AIU" refresh dummy
check "refresh em bg re-checa frescor sob o lock" "$c0" "$(calls)"
uenv AI_STATUSLINE_USAGE_PROVIDER=dummy DUMMY_API_KEY=k "$AIU" refresh dummy
check "refresh manual força" "$((c0 + 1))" "$(calls)"

echo "-- prev: plan/balance (chave ausente preserva, null limpa)"
cat >"$PROV/pp.sh" <<'EOS'
provider_kind() { echo windows; }
provider_fetch() { cat >/dev/null </dev/null; cat "$PP_BODY"; }
EOS
echo '.' >"$PROV/pp.jq"
export PP_BODY="$T/pp.json"
ppr() { env -i PATH="$PATH" HOME="$T" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_PROVIDERS_DIR="$PROV" AI_USAGE_NOW="$NOW" PP_BODY="$PP_BODY" "$AIU" refresh pp; }
reset_cache
echo '{"plan":"pro","windows":[{"label":"5h","remaining_pct":70,"resets_at":null}],"balance":{"amount":3,"currency":"USD"}}' >"$PP_BODY"; ppr
echo '{"windows":[{"label":"5h","remaining_pct":60,"resets_at":null}]}' >"$PP_BODY"; ppr
check "parcial sem plan/balance: preserva" "pro 3 60" "$(jq -r '[.plan, .balance.amount, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/pp.json")"
echo '{"plan":null,"balance":null,"windows":[{"label":"5h","remaining_pct":55,"resets_at":null}]}' >"$PP_BODY"; ppr
check "null explícito limpa plan/balance" "null null 55" "$(jq -r '[.plan, .balance, .windows[0].remaining_pct] | map(tostring) | join(" ")' "$CACHE/pp.json")"

echo "-- ingest com lock ocupado"
reset_cache; mkdir -p "$CACHE/dummy.lock"; echo "$NOW" >"$CACHE/dummy.lock/epoch"
echo '{"x-dummy-remaining":"40","x-dummy-reset":"'$((NOW + 3600))'"}' | uenv "$AIU" ingest dummy
check "lock ocupado: ingest pula" "no" "$([ -e "$CACHE/dummy.json" ] && echo yes || echo no)"
rm -rf "$CACHE/dummy.lock"
echo '{"x-dummy-remaining":"40","x-dummy-reset":"'$((NOW + 3600))'"}' | uenv "$AIU" ingest dummy
check "sem lock: ingest grava" "40" "$(jq -r '.windows[0].remaining_pct' "$CACHE/dummy.json")"
check "ingest libera o lock" "no" "$([ -d "$CACHE/dummy.lock" ] && echo yes || echo no)"

echo "-- conta por credencial (provider_account)"
cat >"$PROV/acct.sh" <<'EOS'
provider_kind() { echo windows; }
provider_account() { case "${AI_USAGE_HARNESS:-}" in pi) echo pi ;; opencode) echo 'Bad Tag!' ;; *) echo default ;; esac; }
provider_fetch() { cat "$PP_BODY"; }
EOS
echo '.' >"$PROV/acct.jq"
cp "$FIX/providers/dummy.headers.jq" "$PROV/acct.headers.jq"
echo '{"windows":[{"label":"5h","remaining_pct":33,"resets_at":null}]}' >"$PP_BODY"
reset_cache
acr() { env -i PATH="$PATH" HOME="$T" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_PROVIDERS_DIR="$PROV" AI_USAGE_NOW="$NOW" PP_BODY="$PP_BODY" "$AIU" "$@"; }
acr refresh acct --harness pi; acr refresh acct; acr refresh acct --harness opencode
check "arquivos: acct@pi.json e acct.json (tag inválida → default)" "acct.json acct@pi.json" "$(cd "$CACHE" && ls acct*.json | tr '\n' ' ' | sed 's/ $//')"
echo '{"x-dummy-remaining":"20","x-dummy-reset":"'$((NOW + 3600))'"}' | acr ingest acct --harness pi
check "ingest com harness pi grava o mesmo arquivo que o pi lê" "passive 20" "$(jq -r '[.source, .windows[0].remaining_pct] | join(" ")' "$CACHE/acct@pi.json")"
check "default intocado pelo ingest do pi" "active" "$(jq -r .source "$CACHE/acct.json")"
check "segment do pi lê acct@pi.json" "⏳ 5h 20% ↻1h00" "$(printf '{"provider":"acct"}' | env -i PATH="$PATH" HOME="$T" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_PROVIDERS_DIR="$PROV" AI_USAGE_NOW="$NOW" AI_USAGE_NO_BG=1 AI_STATUSLINE_USAGE_PROVIDER=acct "$AIU" segment --harness pi --plain)"

echo "== tests/usage/test-*.sh =="
for t in "$DIR"/usage/test-*.sh; do
  [ -e "$t" ] || continue
  echo "▶ $(basename "$t")"
  bash "$t" || FAILED=1
done

exit $FAILED
