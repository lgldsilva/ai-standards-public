#!/usr/bin/env bash
# test-copilot.sh — provider copilot: fixture sanitizado, stub HTTP, cache temporário e
# credenciais FALSAS (nenhuma real; HOME isolado; PATH com gh stub). Chamado por test-usage.sh.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AIU="$DIR/../../statusline/usage/ai-usage"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc esperado obtido
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CACHE="$T/cache"; HOMEX="$T/home"; mkdir -p "$T/bin" "$HOMEX"
NOW=1791633600    # 2026-10-10T12:00:00Z
RESET=1793491200  # 2026-11-01T00:00:00Z (quota_reset_date)

# Tokens FALSOS (só para o teste)
TK_CLI=gho_TEST_ONLY_cli_0000000000000000
TK_APPS=gho_TEST_ONLY_apps_000000000000000
TK_PI=ghu_TEST_ONLY_pi_00000000000000000
TK_OC=gho_TEST_ONLY_oc_0000000000000000000
TK_ENV=gho_TEST_ONLY_env_00000000000000
TK_GH=gho_TEST_ONLY_gh_000000000000000000

# stub HTTP: headers por stdin; 200 só se a linha STUB_OK estiver presente.
# Registra contagem e argv (só a URL). Nunca registra headers.
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB_ARGV"
echo x >>"$STUB_COUNT"
hdr=$(cat)
[ "${STUB_FAIL:-}" = 1 ] && exit 22
printf '%s\n' "$hdr" | grep -qxF -- "$STUB_OK" || exit 22
cat "$STUB_BODY"
STUB
chmod +x "$T/http"

# gh stub: só responde "auth token" quando STUB_GH está definido
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
[ "${1:-}" = auth ] && [ "${2:-}" = token ] && [ -n "${STUB_GH:-}" ] && printf '%s\n' "$STUB_GH"
exit 0
GH
chmod +x "$T/bin/gh"

# ambiente isolado: nenhuma credencial real herdada (env -i); HOME temporário
uenv() {
  env -i PATH="$T/bin:$PATH" HOME="$HOMEX" AI_USAGE_CACHE_DIR="$CACHE" \
    AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$NOW" AI_USAGE_BG_SYNC=1 \
    STUB_COUNT="$T/count" STUB_ARGV="$T/argv" STUB_BODY="$T/body.json" \
    STUB_OK="${STUB_OK:-}" STUB_FAIL="${STUB_FAIL:-}" STUB_GH="${STUB_GH:-}" \
    "$@"
}
reset() { rm -rf "$CACHE" "$HOMEX" "$T/count"; : >"$T/argv"; mkdir -p "$HOMEX"; }
calls() { [ -f "$T/count" ] && wc -l <"$T/count" | tr -d ' ' || echo 0; }
CFILE=copilot.json
cache_field() { jq -c "$1" "$CACHE/$CFILE" 2>/dev/null; }
cache_raw() { jq -r "$1" "$CACHE/$CFILE" 2>/dev/null; }
body_fixture() { cp "$FIX/copilot.json" "$T/body.json"; }
# premium_interactions com cota: body_quota ENTITLEMENT REMAINING PERCENT|null
body_quota() {
  jq --argjson e "$1" --argjson r "$2" --argjson p "$3" \
    '.quota_snapshots.premium_interactions |= (.has_quota = true | .entitlement = $e | .remaining = $r | .percent_remaining = $p)' \
    "$FIX/copilot.json" >"$T/body.json"
}
# credenciais no HOME de teste (formatos reais: JSONC do CLI, apps.json, auth.json do pi/opencode)
home_cli() {
  mkdir -p "$HOMEX/.copilot"
  printf '// comentário\n// gerenciado\n{\n  "authTokens": {\n    "https://github.com:test-user:github": {\n      "token": "%s"\n    }\n  }\n}\n' "$1" >"$HOMEX/.copilot/config.json"
}
home_apps() {
  mkdir -p "$HOMEX/.config/github-copilot"
  printf '{"github.com:Iv1.test":{"githubAppId":"Iv1.test","oauth_token":"%s","user":"test-user"}}\n' "$1" >"$HOMEX/.config/github-copilot/apps.json"
}
home_pi() {
  mkdir -p "$HOMEX/.pi/agent"
  printf '{"github-copilot":{"access":"tid=TEST_ONLY","expires":1,"refresh":"%s","type":"oauth"}}\n' "$1" >"$HOMEX/.pi/agent/auth.json"
}
home_oc() {
  mkdir -p "$HOMEX/.local/share/opencode"
  printf '{"github-copilot":{"access":"TEST_ONLY","expires":1,"refresh":"%s","type":"oauth"}}\n' "$1" >"$HOMEX/.local/share/opencode/auth.json"
}

echo "== copilot =="

reset; home_cli "$TK_CLI"; body_fixture
STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" refresh copilot
check "fixture real: ok, plano, sem janela (has_quota=false)" \
  '{"ok":true,"error":null,"plan":"individual","windows":[]}' "$(cache_field '{ok,error,plan,windows}')"
check "CLI do Copilot: 1 chamada (esquema token)" 1 "$(calls)"
check "get sem janela = segmento vazio" "" "$(STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" get copilot --plain)"

reset; home_cli "$TK_CLI"; body_quota 300 231 77
STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" refresh copilot
check "premium: label mês, percent_remaining, resets_at do dia" \
  "{\"label\":\"mês\",\"remaining_pct\":77,\"resets_at\":$RESET,\"window_s\":2592000}" "$(cache_field '.windows[0]')"
check "render: ⏳ mês 23% ↻21d12h" "⏳ mês 23% ↻21d12h" \
  "$(STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" get copilot --plain)"

reset; home_cli "$TK_CLI"; body_quota 300 90 null
STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" refresh copilot
check "sem percent_remaining: remaining/entitlement = 30%" 30 "$(cache_field '.windows[0].remaining_pct')"

reset; home_cli "$TK_CLI"
jq '.quota_snapshots.premium_interactions |= (.has_quota = true | .unlimited = true | .percent_remaining = 100)' \
  "$FIX/copilot.json" >"$T/body.json"
STUB_OK="Authorization: token $TK_CLI" uenv "$AIU" refresh copilot
check "ilimitado: sem janela, plano mantido" '{"plan":"individual","windows":[]}' "$(cache_field '{plan,windows}')"

reset; home_cli "$TK_CLI"; home_apps "$TK_APPS"; body_fixture
STUB_OK="Authorization: Bearer $TK_APPS" uenv "$AIU" refresh copilot
check "CLI rejeitado → apps.json com Bearer" "true" "$(cache_field .ok)"
check "ordem: cli(token,Bearer) + apps(token,Bearer) = 4 chamadas" 4 "$(calls)"

check "token fora de argv (stub só vê a URL)" 0 "$(grep -c TEST_ONLY "$T/argv")"
if grep -rq "TEST_ONLY" "$CACHE" 2>/dev/null; then fail "token encontrado no cache"; else pass "token fora do cache"; fi
check "dir do cache 0700" "1" "$(find "$CACHE" -maxdepth 0 -perm 700 | wc -l | tr -d ' ')"
check "arquivo do cache 0600" "1" "$(find "$CACHE/copilot.json" -maxdepth 0 -perm 600 | wc -l | tr -d ' ')"

reset; home_pi "$TK_PI"; body_fixture
STUB_OK="Authorization: token $TK_PI" uenv "$AIU" refresh copilot
check "pi sem harness pi: nocred (fonte não se aplica)" "false nocred" "$(cache_raw '[.ok,.error]|join(" ")')"
check "pi sem harness: nenhuma chamada HTTP" 0 "$(calls)"
reset; home_pi "$TK_PI"; body_fixture
STUB_OK="Authorization: token $TK_PI" uenv "$AIU" refresh copilot --harness pi
CFILE=copilot@pi.json
check "pi com harness pi: refresh ok (refresh token, esquema token)" "true" "$(cache_field .ok)"

reset; home_oc "$TK_OC"; body_fixture
STUB_OK="Authorization: token $TK_OC" uenv "$AIU" refresh copilot --harness opencode
CFILE=copilot@opencode.json
check "opencode com harness opencode: ok" "true" "$(cache_field .ok)"

CFILE=copilot.json
reset; body_fixture
STUB_OK="Authorization: token $TK_ENV" uenv GH_TOKEN="$TK_ENV" "$AIU" refresh copilot
check "env GH_TOKEN: ok" "true" "$(cache_field .ok)"

reset; body_fixture
STUB_OK="Authorization: token $TK_GH" STUB_GH="$TK_GH" uenv "$AIU" refresh copilot
check "gh auth token (último recurso): ok" "true" "$(cache_field .ok)"

reset
uenv "$AIU" refresh copilot
check "sem credencial: nocred" "false nocred" "$(cache_raw '[.ok,.error]|join(" ")')"
check "nocred sem HTTP" 0 "$(calls)"
check "nocred: segmento vazio" "" "$(uenv "$AIU" get copilot --plain)"

reset; home_cli "$TK_CLI"; body_fixture
STUB_OK="Authorization: token outro-token" uenv "$AIU" refresh copilot
check "credencial rejeitada: erro http" "false http" "$(cache_raw '[.ok,.error]|join(" ")')"
if grep -rq "TEST_ONLY" "$CACHE" 2>/dev/null; then fail "rejeitada: token no cache"; else pass "rejeitada: token fora do cache"; fi

exit $FAILED
