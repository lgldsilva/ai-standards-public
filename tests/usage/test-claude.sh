#!/usr/bin/env bash
# test-claude.sh — provider "claude" (cota OAuth da assinatura). Chamado por tests/test-usage.sh.
# Tokens são FAKE-*. O stub HTTP só registra veredito dos headers (nunca o token) e
# recebe tudo por stdin; um token em argv seria detectado como argv-leak.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../../statusline/usage"
AIU="$ROOT/ai-usage"
LIB="$ROOT/lib"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"; HOME_T="$T/home"; NOW=1791597600
mkdir -p "$HOME_T/.claude" "$HOME_T/.pi/agent" "$T/bin"

# stub HTTP: conta chamadas; registra só auth-claude/auth-pi/auth-none e beta-ok
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo x >>"$STUB_COUNT"
case "$*" in *FAKE*) echo "argv-leak" >>"$STUB_LOG" ;; esac
hdr=$(cat)
case "$hdr" in
  *"Bearer FAKE-PI-"*) echo "auth-pi" >>"$STUB_LOG" ;;
  *"Bearer FAKE-CLAUDE-"*) echo "auth-claude" >>"$STUB_LOG" ;;
  *) echo "auth-none" >>"$STUB_LOG" ;;
esac
case "$hdr" in *"anthropic-beta: oauth-2025-04-20"*) echo "beta-ok" >>"$STUB_LOG" ;; esac
[ "${STUB_FAIL:-}" = 1 ] && exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"

# stub Keychain (macOS): só responde se o teste preparou KEYCHAIN_JSON; senão "não achado"
cat >"$T/bin/security" <<'SEC'
#!/usr/bin/env bash
[ -n "${KEYCHAIN_JSON:-}" ] && [ -f "$KEYCHAIN_JSON" ] || exit 44
[ "$1" = find-generic-password ] && cat "$KEYCHAIN_JSON"
SEC
chmod +x "$T/bin/security"

# ambiente isolado: HOME falso, cache temporário, relógio fixo, refresh síncrono
uenv() {
  env -i PATH="$T/bin:$PATH" HOME="$HOME_T" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 \
    STUB_COUNT="$T/count" STUB_LOG="$T/log" STUB_BODY="$T/body.json" \
    STUB_FAIL="${STUB_FAIL:-}" KEYCHAIN_JSON="${KEYCHAIN_JSON:-}" "$@"
}
calls() { if [ -f "$T/count" ]; then wc -l <"$T/count" | tr -d ' '; else echo 0; fi; }
log() { paste -sd' ' "$T/log" 2>/dev/null; }
reset() { rm -rf "$CACHE" "$T/count" "$T/log" "$HOME_T/.claude/.credentials.json" "$HOME_T/.pi/agent/auth.json"; }
body_fixture() { cp "$FIX/claude.json" "$T/body.json"; }
ms() { echo $(( (NOW + $1) * 1000 )); } # deslocamento em s → epoch ms (expiresAt)
claude_creds() { # token expires_ms → credencial do Claude Code (falsa)
  jq -nc --arg t "$1" --argjson e "$2" \
    '{claudeAiOauth:{accessToken:$t, refreshToken:"FAKE-REFRESH", expiresAt:$e, subscriptionType:"pro"}}' \
    >"$HOME_T/.claude/.credentials.json"
  chmod 600 "$HOME_T/.claude/.credentials.json"
}
pi_auth() { # type token expires_ms → ~/.pi/agent/auth.json (falso)
  jq -nc --arg ty "$1" --arg t "$2" --argjson e "$3" \
    '{anthropic:{type:$ty, refresh:"FAKE-REFRESH", access:$t, expires:$e}}' >"$HOME_T/.pi/agent/auth.json"
  chmod 600 "$HOME_T/.pi/agent/auth.json"
}
cache_field() { jq -r "$1" "$CACHE/claude.json"; }

echo "== mapeamento (fixture real + headers) =="
out=$(jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.jq" "$FIX/claude.json")
check "fixture: 5h 23% usado → 77%; sem 16% → 84%" \
  '{"windows":[{"label":"5h","remaining_pct":77,"resets_at":1791607199,"window_s":18000},{"label":"sem","remaining_pct":84,"resets_at":1791928799,"window_s":604800}]}' "$out"
out=$(jq '.seven_day=null | .seven_day_opus={utilization:40,resets_at:"2026-10-13T21:59:59Z"} | .seven_day_sonnet={utilization:55.5,resets_at:"2026-10-14T10:00:00+00:00"}' "$FIX/claude.json" \
  | jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.jq")
check "seven_day null → sem pela modelo-específica mais restritiva (sonnet 55.5% → 45%)" \
  '{"windows":[{"label":"5h","remaining_pct":77,"resets_at":1791607199,"window_s":18000},{"label":"sem","remaining_pct":45,"resets_at":1791972000,"window_s":604800}]}' "$out"
out=$(echo '{"five_hour":null,"seven_day":null,"extra_usage":null}' | jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.jq")
check "corpo sem janelas → saída vazia (core grava parse, não ok)" "" "$out"
out=$(jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.headers.jq" "$FIX/claude-headers.json")
check "headers: fração 0.23 → 5h 77%; 0.16 → sem 84%" \
  '{"windows":[{"label":"5h","remaining_pct":77,"resets_at":1791604800,"window_s":18000},{"label":"sem","remaining_pct":84,"resets_at":1791856800,"window_s":604800}]}' "$out"
out=$(echo '{"anthropic-ratelimit-unified-5h-utilization":"23","anthropic-ratelimit-unified-5h-reset":"1791604800"}' \
  | jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.headers.jq")
check "headers: escala 0-100 (23) também → 77%" \
  '{"windows":[{"label":"5h","remaining_pct":77,"resets_at":1791604800,"window_s":18000}]}' "$out"
out=$(echo '{"anthropic-ratelimit-unified-5h-utilization":"1","anthropic-ratelimit-unified-7d-utilization":"0.01"}' \
  | jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.headers.jq" | jq -c '[.windows[].remaining_pct]')
check "headers: 1 = 100% usado (fração) → 0%; 0.01 → 99%" '[0,99]' "$out"
out=$(echo '{"content-type":"application/json"}' | jq -c -L "$LIB" --argjson now "$NOW" -f "$ROOT/providers/claude.headers.jq")
check "headers ausentes → saída vazia (no-op)" "" "$out"

echo "== credencial e fetch (Claude Code) =="
reset; claude_creds "FAKE-CLAUDE-OK-1" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude
check "refresh ok grava schema v1 (active)" "true active" "$(cache_field '[.ok, .source] | join(" ")')"
check "Bearer do Claude Code + anthropic-beta via stdin" "auth-claude beta-ok" "$(log)"
check "token nunca em argv" "none" "$(grep -q argv-leak "$T/log" 2>/dev/null && echo leak || echo none)"
check "1 chamada HTTP" 1 "$(calls)"
check "segmento plain (5h 23%, sem 16%)" "⏳ 5h 23% ↻2h39 · sem 16% ↻3d19h" "$(uenv "$AIU" get claude --plain)"
check "get com cache fresco: sem nova chamada" 1 "$(calls)"
if grep -rqs 'FAKE-' "$CACHE"; then fail "token vazou para o cache"; else pass "token fora do cache"; fi
check "arquivo do cache 0600" "-rw-------" "$(ls -l "$CACHE/claude.json" | cut -c1-10)"

echo "-- expirado / sem credencial: nocred, sem HTTP, sem escrita em credencial --"
reset; claude_creds "FAKE-CLAUDE-OLD-1" "$(ms -10)"; body_fixture
cs0=$(cksum <"$HOME_T/.claude/.credentials.json")
uenv "$AIU" refresh claude
check "token expirado → nocred" "false nocred" "$(cache_field '[.ok, .error] | join(" ")')"
check "token expirado: nenhuma chamada HTTP" 0 "$(calls)"
check "credencial intocada (sem refresh)" "$cs0" "$(cksum <"$HOME_T/.claude/.credentials.json")"
reset; claude_creds "FAKE-CLAUDE-OLD-2" "$(ms 0)"; body_fixture
uenv "$AIU" refresh claude
check "expiresAt == agora → expirado (nocred)" "false nocred" "$(cache_field '[.ok, .error] | join(" ")')"
reset; body_fixture; uenv "$AIU" refresh claude
check "sem nenhuma credencial → nocred" "false nocred" "$(cache_field '[.ok, .error] | join(" ")')"
check "sem credencial: nenhuma chamada HTTP" 0 "$(calls)"

echo "-- Keychain (macOS: arquivo ausente) --"
reset; body_fixture
printf '{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-KC-1","expiresAt":%s}}' "$(ms 3600)" >"$T/keychain.json"
KEYCHAIN_JSON="$T/keychain.json" uenv "$AIU" refresh claude
check "keychain usado quando o arquivo não existe" "auth-claude beta-ok" "$(log)"
check "keychain: segmento ok" "true" "$(cache_field '.ok | tostring')"

echo "-- harness pi: ~/.pi/agent/auth.json (oauth) antes do Claude Code --"
reset; claude_creds "FAKE-CLAUDE-OK-2" "$(ms 3600)"; pi_auth oauth "FAKE-PI-OK-1" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude --harness pi
check "pi: token do pi usado" "auth-pi beta-ok" "$(log)"
reset; claude_creds "FAKE-CLAUDE-OK-2" "$(ms 3600)"; pi_auth oauth "FAKE-PI-OK-1" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude
check "sem harness pi: token do Claude Code" "auth-claude beta-ok" "$(log)"
reset; claude_creds "FAKE-CLAUDE-OK-3" "$(ms 3600)"; pi_auth oauth "FAKE-PI-OLD-1" "$(ms -5)"; body_fixture
uenv "$AIU" refresh claude --harness pi
check "pi expirado: cai para o Claude Code" "auth-claude beta-ok" "$(log)"
reset; claude_creds "FAKE-CLAUDE-OK-3" "$(ms 3600)"; pi_auth api_key "FAKE-PI-KEY-1" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude --harness pi
check "pi type api_key não é assinatura: ignorado" "auth-claude beta-ok" "$(log)"
reset; claude_creds "FAKE-CLAUDE-OK-3" "$(ms 3600)"; pi_auth oauth "FAKE-PI-SKEW-1" "$(ms 9)"; body_fixture
uenv "$AIU" refresh claude --harness pi
check "pi a 9 s de expirar (skew 60 s) cai para o Claude Code" "auth-claude beta-ok" "$(log)"
check "skew: conta default (claude.json)" "true" "$(cache_field .ok)"
reset; pi_auth oauth "FAKE-PI-OK-1" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude --harness pi
check "pi válido: cache em claude@pi.json" "true" "$(jq -r .ok "$CACHE/claude@pi.json")"
check "pi válido: claude.json não é tocado" "no" "$([ -e "$CACHE/claude.json" ] && echo yes || echo no)"
reset; claude_creds "FAKE-CLAUDE-SKEW" "$(ms 30)"
uenv "$AIU" refresh claude
check "Claude Code a 30 s de expirar → nocred" "false nocred" "$(cache_field '[.ok, .error] | join(" ")')"
reset; pi_auth oauth "FAKE-PI-OLD-2" "$(ms -5)"
uenv "$AIU" refresh claude --harness pi
check "pi expirado sem outra fonte → nocred" "false nocred" "$(cache_field '[.ok, .error] | join(" ")')"

echo "-- erros e dado antigo --"
reset; claude_creds "FAKE-CLAUDE-OK-4" "$(ms 3600)"; body_fixture
uenv "$AIU" refresh claude
STUB_FAIL=1 uenv "$AIU" refresh claude
check "erro HTTP: ok:false, error http, último dado preservado" "false http 5h" \
  "$(cache_field '[.ok, .error, .windows[0].label] | join(" ")')"
reset; claude_creds "FAKE-CLAUDE-OK-5" "$(ms 3600)"; echo '{"five_hour":null,"seven_day":null}' >"$T/body.json"
uenv "$AIU" refresh claude
check "corpo sem janelas → error parse" "false parse" "$(cache_field '[.ok, .error] | join(" ")')"

echo "== ingest passivo (headers unificados) =="
reset
uenv "$AIU" ingest claude <"$FIX/claude-headers.json"
check "ingest grava source passive com 77/84" "passive 77 84" \
  "$(cache_field '[.source, .windows[0].remaining_pct, .windows[1].remaining_pct] | join(" ")')"
check "ingest sem chamada HTTP" 0 "$(calls)"
check "ingest segmento (cache fresco, ↻2h00)" "⏳ 5h 23% ↻2h00 · sem 16% ↻3d" "$(uenv "$AIU" get claude --plain)"
check "get após ingest fresco: ainda sem HTTP" 0 "$(calls)"
reset
uenv "$AIU" ingest claude <<<'{}'
check "ingest sem headers unificados: no-op (sem cache)" "no" "$([ -e "$CACHE/claude.json" ] && echo yes || echo no)"

echo "== portabilidade (bash 3.2 / jq 1.6) =="
if grep -nE 'declare -A|mapfile|readarray|coproc|\$\{[A-Za-z_]+(\^\^|,,)\}|\|&' \
    "$ROOT/providers/claude.sh" >/dev/null; then
  fail "construção fora do bash 3.2"
else
  pass "sem construções fora do bash 3.2"
fi
if grep -nE '\b(trim|ltrim|rtrim|abs|pick|toarray|have_decnum)\b' \
    "$ROOT/providers/claude.jq" "$ROOT/providers/claude.headers.jq" >/dev/null; then
  fail "builtin de jq > 1.6"
else
  pass "só builtins de jq 1.6"
fi

exit $FAILED
