#!/usr/bin/env bash
# test-cursor.sh — provider cursor: mapeamento (fixture real), credencial, cookie, erros. Sem rede.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../../statusline/usage"
AIU="$ROOT/ai-usage"
LIB="$ROOT/lib"
JQF="$ROOT/providers/cursor.jq"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"
NOW=$(jq -n '"2026-10-10T12:00:00Z" | fromdateiso8601')
RESET=$(jq -n '"2026-10-11T22:22:24Z" | fromdateiso8601')

# JWT fake (sem assinatura real); o token nunca vai para o cache nem para a saída
b64u() { printf '%s' "$1" | base64 | tr -d '=\n' | tr '+/' '-_'; }
mkjwt() { # exp → header.payload.sig  (claims fora de "$(...)": bash 3.2 estraga \" aninhado)
  local claims
  claims="{\"sub\":\"auth0|user_FAKE0000000000000001\",\"exp\":$1}"
  printf '%s.%s.%s' "$(b64u '{"alg":"HS256","typ":"JWT"}')" "$(b64u "$claims")" "fakesig"
}
TOK=$(mkjwt $((NOW + 100000)))
OLD=$(mkjwt $((NOW - 10)))
COOKIE_LINE="Cookie: WorkosCursorSessionToken=user_FAKE0000000000000001%3A%3A$TOK"

# stub HTTP: registra só a URL e se o cookie confere (nunca o valor)
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
in=$(cat)
printf '%s\n' "$1" >>"$STUB_URLS"
case "$in" in *"$STUB_COOKIE_LINE"*) echo ok >>"$STUB_COOKIE" ;; *) echo bad >>"$STUB_COOKIE" ;; esac
if [ -n "${STUB_FAIL_PATH:-}" ]; then case "$1" in *"$STUB_FAIL_PATH"*) exit 22 ;; esac; fi
cat "$STUB_BODY"
STUB
chmod +x "$T/http"

# ambiente isolado: HOME temporário (sem credenciais reais), cache temporário, stub HTTP
uenv() {
  env -i PATH="$PATH" HOME="$T" AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_HTTP="$T/http" \
    AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 STUB_URLS="$T/urls" STUB_COOKIE="$T/cookie" \
    STUB_BODY="$FIX/cursor.json" STUB_COOKIE_LINE="$COOKIE_LINE" "$@"
}
reset() { rm -rf "$CACHE" "$T/urls" "$T/cookie" "$T/.config" "$T/.local"; }
calls() { if [ -f "$T/urls" ]; then wc -l <"$T/urls" | tr -d ' '; else echo 0; fi; }
CFILE=cursor.json
field() { jq -r "$1" "$CACHE/$CFILE" 2>/dev/null; }
write_auth() { # token → ~/.config/cursor/auth.json (com refreshToken, que o provider ignora)
  mkdir -p "$T/.config/cursor"
  printf '{"accessToken":"%s","refreshToken":"fake-refresh"}' "$1" >"$T/.config/cursor/auth.json"
}
setup_ok() { reset; write_auth "$TOK"; uenv "$AIU" refresh cursor >/dev/null; }

echo "== mapeamento (fixture real) =="
mp() { jq -c -L "$LIB" --argjson now "$NOW" -f "$JQF"; }
check "plano pro + janela mês 56% (100 - totalPercentUsed 44.2)" \
  '{"plan":"pro","windows":[{"label":"mês","remaining_pct":56,"resets_at":'"$RESET"',"window_s":2592000}]}' \
  "$(mp <"$FIX/cursor.json")"
check "fallback: média auto/api (20,40 → 70%)" "70" \
  "$(printf '%s' '{"billingCycleEnd":"2026-10-11T22:22:24Z","individualUsage":{"plan":{"autoPercentUsed":20,"apiPercentUsed":40}}}' | mp | jq -r '.windows[0].remaining_pct')"
check "fallback: used/limit (500/2000 → 75%)" "75" \
  "$(printf '%s' '{"billingCycleEnd":"2026-10-11T22:22:24Z","individualUsage":{"plan":{"used":500,"limit":2000}}}' | mp | jq -r '.windows[0].remaining_pct')"
if printf '%s' '{"individualUsage":{}}' | mp >/dev/null 2>&1; then fail "sem percentual deve falhar"; else pass "sem percentual: jq falha (vira parse)"; fi

echo "== credencial =="
reset
uenv "$AIU" refresh cursor >/dev/null
check "sem credencial: nocred" "false nocred" "$(field '[.ok, .error] | join(" ")')"
check "sem credencial: nenhuma chamada HTTP" 0 "$(calls)"

reset; write_auth "$OLD"
uenv "$AIU" refresh cursor >/dev/null
check "JWT expirado: nocred" "false nocred" "$(field '[.ok, .error] | join(" ")')"
check "JWT expirado: nenhuma chamada HTTP" 0 "$(calls)"

setup_ok
check "refresh ok com accessToken válido" "true" "$(field .ok)"
check "plano, label, remaining e reset" "pro mês 56 $RESET" \
  "$(field '[.plan, .windows[0].label, .windows[0].remaining_pct, .windows[0].resets_at] | join(" ")')"
check "2 chamadas: auth/me depois usage-summary" \
  "https://cursor.com/api/auth/me https://cursor.com/api/usage-summary" \
  "$(tr '\n' ' ' <"$T/urls" | sed 's/ $//')"
check "cookie = WorkosCursorSessionToken=<uid após |>%3A%3A<token> nas 2 chamadas" "ok ok" \
  "$(tr '\n' ' ' <"$T/cookie" | sed 's/ $//')"
if grep -rqF "$TOK" "$CACHE" "$T/urls" 2>/dev/null; then fail "token vazou para cache/urls"; else pass "token fora do cache"; fi
if uenv "$AIU" get cursor --json | grep -qF "$TOK"; then fail "token na saída de get"; else pass "token fora da saída de get"; fi

if command -v sqlite3 >/dev/null 2>&1; then
  reset; mkdir -p "$T/.config/Cursor/User/globalStorage"
  sqlite3 "$T/.config/Cursor/User/globalStorage/state.vscdb" \
    "CREATE TABLE ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB); INSERT INTO ItemTable VALUES ('cursorAuth/accessToken', '$TOK');"
  uenv "$AIU" refresh cursor >/dev/null
  CFILE=cursor@app.json
  check "fallback state.vscdb: refresh ok" "true" "$(field .ok)"
  check "fallback state.vscdb: 2 chamadas" 2 "$(calls)"
  CFILE=cursor.json
else
  pass "sqlite3 ausente: fallback state.vscdb pulado"
fi

echo "== erros HTTP =="
reset; write_auth "$TOK"
uenv STUB_FAIL_PATH=auth/me "$AIU" refresh cursor >/dev/null
check "auth/me recusado (401/403) → nocred" "false nocred" "$(field '[.ok, .error] | join(" ")')"
check "auth/me recusado: só 1 chamada" 1 "$(calls)"

setup_ok
uenv STUB_FAIL_PATH=usage-summary "$AIU" refresh cursor >/dev/null
check "usage-summary falha → http" "false http" "$(field '[.ok, .error] | join(" ")')"
check "falha mantém último dado (56%)" "56" "$(field '.windows[0].remaining_pct')"
printf '{}' >"$T/empty.json"
setup_ok
uenv STUB_BODY="$T/empty.json" "$AIU" refresh cursor >/dev/null
check "corpo sem percentual → parse" "false parse" "$(field '[.ok, .error] | join(" ")')"

echo "== render =="
setup_ok
check "get --plain: segmento" "⏳ mês 44% ↻1d10h" "$(uenv "$AIU" get cursor --plain)"
reset
check "sem credencial: segmento vazio" "" "$(uenv "$AIU" get cursor --plain)"

exit $FAILED
