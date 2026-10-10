#!/usr/bin/env bash
# test-xai.sh — provider xai (SuperGrok): credenciais e expiração, conta do cache, mapeamento
# (fixture real semanal + sintética mensal), fallback de saldo. Chamado por tests/test-usage.sh.
# Stub HTTP por URL (token só via stdin, nunca em argv/log); HOME/GROK_HOME/XDG_DATA_HOME temporários,
# nunca lê credenciais reais. Tokens são falsos (FAKE-*) e não podem aparecer no cache nem na saída.
# shellcheck disable=SC2012,SC2119,SC2120
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$DIR/../../statusline/usage"
AIU="$ROOT/ai-usage"
LIB="$ROOT/lib"
J="$ROOT/providers/xai.jq"
FIX="$DIR/fixtures"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0
check() { # desc expected actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (esperado: [$2] obtido: [$3])"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
NOW=1800000000                       # 2027-01-15T08:00:00Z
REAL_END=1791674732                  # fim do currentPeriod da fixture real (2026-10-10T23:25:32Z)
REAL_CLOCK=$((REAL_END - 3 * 3600))  # 3 h antes do reset semanal
FAKE_GROK="xai-FAKE-GROK-0001"
FAKE_PI="xai-FAKE-PI-0002"
FAKE_MGMT="xai-FAKE-MGMT-0003"
FAKE_OC="xai-FAKE-OC-0004"

# stub HTTP: $1 = URL; headers por stdin (nunca gravados). Loga host, auth e header de CLI.
cat >"$T/http" <<'STUB'
#!/usr/bin/env bash
url=$1
hdr=$(cat)
printf '%s\n' "$*" >>"$STUB_ARGV"
case "$url" in
  *cli-chat-proxy*) host=billing; want=$STUB_WANT_BILLING ;;
  *management-api*) host=mgmt; want=$STUB_WANT_MGMT ;;
  *) echo "other" >>"$STUB_LOG"; exit 7 ;;
esac
auth=none
case "$hdr" in *"Authorization: Bearer $want"*) auth=ok ;; *Authorization:*) auth=wrong ;; esac
xh=none
case "$hdr" in *"x-xai-token-auth: xai-grok-cli"*) xh=ok ;; esac
echo "$host auth=$auth xh=$xh" >>"$STUB_LOG"
[ "${STUB_FAIL_HOST:-}" = "$host" ] && exit 22
if [ "$host" = billing ]; then cat "$STUB_BODY_BILLING"; else cat "$STUB_BODY_MGMT"; fi
STUB
chmod +x "$T/http"

scenario() { # nome → casa isolada (HOME, cache, logs) e estado padrão
  H="$T/$1"; CACHE="$H/cache"; LOG="$H/log"; ARGV="$H/argv"
  mkdir -p "$H"; : >"$LOG"; : >"$ARGV"
  FAIL_HOST=""; MGMT_KEY=""; TEAM=""; WANT_B=""; WANT_M=""; CLOCK=$NOW
  BODY_B="$FIX/xai.json"; BODY_M="$H/mgmt.json"
}
grok_auth() { # expires_at ISO → ~/.grok/auth.json (formato do Grok CLI)
  mkdir -p "$H/.grok"
  printf '{"https://auth.x.ai::b1a00492":{"key":"%s","refresh_token":"FAKE-RT","expires_at":"%s","auth_mode":"oidc"}}' \
    "$FAKE_GROK" "$1" >"$H/.grok/auth.json"
  chmod 600 "$H/.grok/auth.json"
}
oauth_auth() { # arquivo expires_ms token → auth.json OAuth (pi/opencode)
  mkdir -p "$(dirname "$H/$1")"
  printf '{"xai":{"type":"oauth","access":"%s","refresh":"FAKE-RT","expires":%s}}' "$3" "$2" >"$H/$1"
  chmod 600 "$H/$1"
}
body_b() { printf '%s' "$1" >"$H/body.json"; BODY_B="$H/body.json"; }
body_m() { printf '%s' "$1" >"$H/mgmt.json"; BODY_M="$H/mgmt.json"; }
aiu() { # ai-usage com ambiente isolado
  env -i PATH="$PATH" HOME="$H" GROK_HOME="$H/.grok" XDG_DATA_HOME="$H/.local/share" \
    AI_USAGE_CACHE_DIR="$CACHE" AI_USAGE_HTTP="$T/http" AI_USAGE_NOW="$CLOCK" AI_USAGE_BG_SYNC=1 \
    STUB_LOG="$LOG" STUB_ARGV="$ARGV" STUB_BODY_BILLING="$BODY_B" STUB_BODY_MGMT="$BODY_M" \
    STUB_WANT_BILLING="$WANT_B" STUB_WANT_MGMT="$WANT_M" STUB_FAIL_HOST="$FAIL_HOST" \
    XAI_MANAGEMENT_KEY="$MGMT_KEY" XAI_TEAM_ID="$TEAM" "$AIU" "$@"
}
cget() { jq -r "$1" "$CACHE/xai.json" 2>/dev/null; }
ncalls() { wc -l <"$LOG" | tr -d ' '; }
seg() { aiu get xai --plain 2>/dev/null; }
sum() { cksum <"$1" | cut -d' ' -f1,2; }
tagfiles() { # arquivos de cache da conta (xai.json, xai@pi.json...), separados por espaço
  local f out=""
  for f in "$CACHE"/*.json; do [ -e "$f" ] || continue; out="$out${out:+ }${f##*/}"; done
  printf '%s' "$out"
}
leaks() { # há algum token falso em $1...?
  grep -rqF -e "$FAKE_GROK" -e "$FAKE_PI" -e "$FAKE_MGMT" -e "$FAKE_OC" "$@"
}

echo "== xai: sem credencial / expirado =="
scenario sem-cred
aiu refresh xai
check "sem arquivos: nocred gravado" "false nocred" "$(cget '[.ok,.error]|join(" ")')"
check "sem arquivos: nenhuma chamada HTTP" 0 "$(ncalls)"
check "sem arquivos: segmento vazio" "" "$(seg)"

scenario grok-expirado
grok_auth "2027-01-15T07:00:00Z"
WANT_B="$FAKE_GROK"; before=$(sum "$H/.grok/auth.json")
aiu refresh xai
check "grok expirado: nocred" "false nocred" "$(cget '[.ok,.error]|join(" ")')"
check "grok expirado: sem chamada HTTP" 0 "$(ncalls)"
check "grok expirado: auth.json intacto (sem refresh/escrita)" "$before" "$(sum "$H/.grok/auth.json")"

scenario grok-skew
grok_auth "2027-01-15T08:00:30Z"; WANT_B="$FAKE_GROK"
aiu refresh xai
check "grok a 30 s de expirar (skew 60 s): nocred sem HTTP" "false nocred 0" \
  "$(cget '[.ok,.error]|join(" ")') $(ncalls)"

scenario grok-skew-ok
grok_auth "2027-01-15T08:01:01Z"; WANT_B="$FAKE_GROK"
aiu refresh xai
check "grok a 61 s de expirar: válido" "billing auth=ok xh=ok" "$(cat "$LOG")"

scenario grok-sem-expires
mkdir -p "$H/.grok"
printf '{"https://auth.x.ai::b1a00492":{"key":"%s","auth_mode":"oidc"}}' "$FAKE_GROK" >"$H/.grok/auth.json"
WANT_B="$FAKE_GROK"
aiu refresh xai
check "grok sem expires_at: deixa o servidor decidir" "billing auth=ok xh=ok" "$(cat "$LOG")"

scenario grok-varias-entradas
mkdir -p "$H/.grok"
printf '{"https://auth.x.ai::old":{"key":"xai-FAKE-OLD-9","expires_at":"2027-01-15T07:00:00Z"},"https://auth.x.ai::new":{"key":"%s","expires_at":"2027-01-15T10:00:00Z"}}' \
  "$FAKE_GROK" >"$H/.grok/auth.json"
WANT_B="$FAKE_GROK"
aiu refresh xai
check "entrada grok expirada antes de outra válida: usa a válida" "billing auth=ok xh=ok" "$(cat "$LOG")"

scenario pi-expirado
oauth_auth ".pi/agent/auth.json" 1799999000000 "$FAKE_PI"
aiu refresh xai --harness pi
check "pi expirado: nocred sem HTTP" "false nocred 0" "$(cget '[.ok,.error]|join(" ")') $(ncalls)"

scenario pi-api-key
mkdir -p "$H/.pi/agent"
printf '{"xai":{"type":"api_key","access":"%s","expires":1800003600000}}' "$FAKE_PI" >"$H/.pi/agent/auth.json"
aiu refresh xai --harness pi
check "pi type api_key não é assinatura: ignorado (nocred)" "false nocred 0" "$(cget '[.ok,.error]|join(" ")') $(ncalls)"

scenario mgmt-chave-team-invalido
MGMT_KEY=$FAKE_MGMT; TEAM="../x"
aiu refresh xai
check "team id inválido: nocred sem HTTP" "false nocred 0" "$(cget '[.ok,.error]|join(" ")') $(ncalls)"

echo "== xai: primário (billing) =="
scenario primario
grok_auth "2027-01-15T10:00:00.564008396Z"; WANT_B="$FAKE_GROK"; before=$(sum "$H/.grok/auth.json")
BODY_B="$FIX/xai-synthetic-monthly.json"   # sintética mensal: mês, 27,4% usado, saldo 14,46 USD
out=$(aiu refresh xai 2>&1)
check "grok válido (ISO com fração): 1 chamada billing, auth + x-xai-token-auth" \
  "billing auth=ok xh=ok" "$(cat "$LOG")"
check "conta default: xai.json (sem arquivo de conta)" "xai.json" "$(tagfiles)"
check "cache ok, plan do subscriptionTier, provider xai" "true null SuperGrok xai" \
  "$(cget '[.ok,.error,.plan,.provider]|map(tostring)|join(" ")')"
check "janela mensal: mês, restante 73, reset = fim do período" "mês 73 1801353600" \
  "$(cget '.windows[0]|[.label,.remaining_pct,.resets_at]|map(tostring)|join(" ")')"
check "saldo prepaidBalance 1446 centavos = 14.46 USD" "14.46 USD" \
  "$(cget '.balance|[.amount,.currency]|map(tostring)|join(" ")')"
check "segmento" "⏳ mês 27% ↻15d16h 💰 \$14.46" "$(seg)"
if leaks "$CACHE" "$ARGV" "$LOG" || printf '%s' "$out" | grep -qF "$FAKE_GROK"; then fail "token vazou (cache/argv/log/saída)"; else pass "token fora do cache, argv, log e saída"; fi
check "auth.json da fonte não foi regravado (sem refresh)" "$before" "$(sum "$H/.grok/auth.json")"

scenario real-semanal
grok_auth "2026-10-11T00:00:00Z"; WANT_B="$FAKE_GROK"; CLOCK=$REAL_CLOCK
aiu refresh xai
check "fixture real: 1 chamada billing (grok válido)" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "fixture real: janela sem 42 (58% usado), reset = fim do currentPeriod" "sem 42 $REAL_END" \
  "$(cget '.windows[0]|[.label,.remaining_pct,.resets_at]|map(tostring)|join(" ")')"
check "fixture real: plan null (sem subscriptionTier)" "null" "$(cget '.plan')"
check "fixture real: sem saldo (prepaidBalance 0, sem management)" "null" "$(cget '.balance|tojson')"
check "fixture real: segmento semanal ↻3h00" "⏳ sem 58% ↻3h00" "$(seg)"

scenario semanal-top-level
grok_auth "2027-01-15T10:00:00Z"; WANT_B="$FAKE_GROK"
body_b '{"creditUsagePercent":90,"currentPeriod":{"start":"2027-01-08T09:00:00Z","end":"2027-01-15T09:00:00Z"},"prepaidBalance":{"val":-500},"subscriptionTier":"SuperGrok Heavy"}'
aiu refresh xai
check "semanal top-level: rótulo sem, restante 10" "sem 10 1800003600" \
  "$(cget '.windows[0]|[.label,.remaining_pct,.resets_at]|map(tostring)|join(" ")')"
check "prepaidBalance negativo = ausente (sem saldo)" "null" "$(cget '.balance|tojson')"
check "segmento semanal com reset em horas" "⏳ sem 90% ↻1h00" "$(seg)"

scenario sem-dados
grok_auth "2027-01-15T10:00:00Z"; WANT_B="$FAKE_GROK"
body_b '{"foo":1}'
aiu refresh xai
check "corpo sem cota nem saldo: parse (não grava dado vazio)" "false parse" "$(cget '[.ok,.error]|join(" ")')"

scenario http-erro
grok_auth "2027-01-15T10:00:00Z"; WANT_B="$FAKE_GROK"; FAIL_HOST=billing
aiu refresh xai
check "erro HTTP do billing: http" "false http" "$(cget '[.ok,.error]|join(" ")')"
check "erro HTTP: segmento vazio" "" "$(seg)"

echo "== xai: fallback management API =="
scenario fallback-http
grok_auth "2027-01-15T10:00:00Z"; WANT_B="$FAKE_GROK"; FAIL_HOST=billing
MGMT_KEY=$FAKE_MGMT; TEAM=team-123; WANT_M=$FAKE_MGMT
body_m '{"changes":[{"changeOrigin":"PURCHASE","amount":{"val":"-1000"}}],"total":{"val":"-1000"}}'
aiu refresh xai
check "billing falhou: fallback usa management (billing + mgmt, auth ok)" \
  "$(printf 'billing auth=ok xh=ok\nmgmt auth=ok xh=none')" "$(cat "$LOG")"
check "fallback: saldo -total = 10 USD, sem janelas" "true 10 USD 0" \
  "$(cget '[.ok, .balance.amount, .balance.currency, (.windows|length)] | map(tostring) | join(" ")')"
check "fallback: segmento só saldo" "💰 \$10.00" "$(seg)"
if leaks "$CACHE" "$ARGV" "$LOG"; then fail "token de management vazou"; else pass "token de management fora do cache/argv/log"; fi

scenario mgmt-so
MGMT_KEY=$FAKE_MGMT; TEAM=team-123; WANT_M=$FAKE_MGMT
body_m '{"total":{"val":"-1000"}}'
aiu refresh xai
check "sem token de billing: management é chamado (auth ok)" "mgmt auth=ok xh=none" "$(cat "$LOG")"
check "management sem janelas: segmento só saldo" "💰 \$10.00" "$(seg)"

scenario mgmt-zerado
MGMT_KEY=$FAKE_MGMT; TEAM=team-123; WANT_M=$FAKE_MGMT
body_m '{"total":{"val":"250"}}'
aiu refresh xai
check "total positivo (uso acima da compra): saldo 0" "0" "$(cget '.balance.amount')"

scenario mgmt-falha-sem-token
MGMT_KEY=$FAKE_MGMT; TEAM=team-123; WANT_M=$FAKE_MGMT; FAIL_HOST=mgmt
aiu refresh xai
check "sem token e management falha: http (não nocred)" "false http" "$(cget '[.ok,.error]|join(" ")')"

scenario primario-sem-mgmt
grok_auth "2027-01-15T10:00:00Z"; WANT_B="$FAKE_GROK"
MGMT_KEY=$FAKE_MGMT; TEAM=team-123; WANT_M=$FAKE_MGMT
aiu refresh xai
check "billing OK: management não é chamado" "1" "$(ncalls)"

echo "== xai: ordem de fontes (harness) e conta do cache =="
scenario ordem-grok-expirado-pi-valido
grok_auth "2027-01-15T07:00:00Z"; oauth_auth ".pi/agent/auth.json" 1800003600000 "$FAKE_PI"; WANT_B="$FAKE_PI"
BODY_B="$FIX/xai-synthetic-monthly.json"
aiu refresh xai
check "grok expirado: cai para pi válido (token do pi)" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "grok expirado + pi válido: cache da conta pi (xai@pi.json)" "xai@pi.json" "$(tagfiles)"
check "conta pi: segmento lê xai@pi.json" "⏳ mês 27% ↻15d16h 💰 \$14.46" "$(seg)"

scenario ordem-default
grok_auth "2027-01-15T10:00:00Z"; oauth_auth ".pi/agent/auth.json" 1800003600000 "$FAKE_PI"; WANT_B="$FAKE_GROK"
aiu refresh xai
check "sem harness: prefere grok" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "grok válido: conta default mesmo com pi válido" "xai.json" "$(tagfiles)"

scenario ordem-pi
grok_auth "2027-01-15T10:00:00Z"; oauth_auth ".pi/agent/auth.json" 1800003600000 "$FAKE_PI"; WANT_B="$FAKE_PI"
aiu refresh xai --harness pi
check "harness pi: prefere pi" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "harness pi: cache xai@pi.json" "xai@pi.json" "$(tagfiles)"

scenario ordem-pi-skew
grok_auth "2027-01-15T10:00:00Z"; oauth_auth ".pi/agent/auth.json" 1800000009000 "$FAKE_PI"; WANT_B="$FAKE_GROK"
aiu refresh xai --harness pi
check "harness pi, pi a 9 s de expirar: cai para grok (conta default)" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "pi com skew: xai.json, sem xai@pi.json" "xai.json" "$(tagfiles)"

scenario ordem-pi-sem-expires
mkdir -p "$H/.pi/agent"
printf '{"xai":{"type":"oauth","access":"%s","refresh":"FAKE-RT"}}' "$FAKE_PI" >"$H/.pi/agent/auth.json"
WANT_B="$FAKE_PI"
aiu refresh xai --harness pi
check "pi sem expires: deixa o servidor decidir (conta pi)" "xai@pi.json" "$(tagfiles)"

scenario ordem-opencode
oauth_auth ".local/share/opencode/auth.json" 1800003600000 "$FAKE_PI"; WANT_B="$FAKE_PI"
aiu refresh xai --harness opencode
check "opencode: lê ~/.local/share/opencode/auth.json (OAuth)" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "opencode: cache xai@opencode.json" "xai@opencode.json" "$(tagfiles)"

scenario ordem-pi-expirado-opencode-valido
oauth_auth ".pi/agent/auth.json" 1799999000000 "$FAKE_PI"
oauth_auth ".local/share/opencode/auth.json" 1800003600000 "$FAKE_OC"; WANT_B="$FAKE_OC"
aiu refresh xai --harness pi
check "harness pi, pi expirado: cai para opencode e a conta é opencode" "billing auth=ok xh=ok" "$(cat "$LOG")"
check "conta reflete a fonte usada: xai@opencode.json" "xai@opencode.json" "$(tagfiles)"

echo "== xai.jq (mapeamento direto) =="
jx() { jq -c -L "$LIB" --argjson now "$NOW" -f "$J"; }
check "fixture real (currentPeriod WEEKLY): sem 42, reset = fim, sem plano nem saldo" \
  "{\"plan\":null,\"windows\":[{\"label\":\"sem\",\"remaining_pct\":42,\"resets_at\":$REAL_END,\"window_s\":604800}],\"balance\":null}" \
  "$(jq -c -L "$LIB" --argjson now "$REAL_CLOCK" -f "$J" < "$FIX/xai.json")"
check "fixture sintética mensal (config + currentPeriod)" \
  '{"plan":"SuperGrok","windows":[{"label":"mês","remaining_pct":73,"resets_at":1801353600,"window_s":2592000}],"balance":{"amount":14.46,"currency":"USD"}}' \
  "$(jx < "$FIX/xai-synthetic-monthly.json")"
check "sem currentPeriod: rótulo cota, reset null" \
  '{"plan":null,"windows":[{"label":"cota","remaining_pct":95,"resets_at":null}],"balance":null}' \
  "$(printf '%s' '{"creditUsagePercent":5}' | jx)"
check "uso acima de 100 limita em 0" \
  '{"plan":null,"windows":[{"label":"sem","remaining_pct":0,"resets_at":1799366400,"window_s":604800}],"balance":null}' \
  "$(printf '%s' '{"config":{"creditUsagePercent":150,"currentPeriod":{"start":"2027-01-01T00:00:00Z","end":"2027-01-08T00:00:00Z"}}}' | jx)"
check "type MONTHLY vence a duração semanal" \
  '{"plan":null,"windows":[{"label":"mês","remaining_pct":90,"resets_at":1799366400,"window_s":604800}],"balance":null}' \
  "$(printf '%s' '{"config":{"creditUsagePercent":10,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","start":"2027-01-01T00:00:00Z","end":"2027-01-08T00:00:00Z"}}}' | jx)"
check "type DAILY vence a duração mensal" \
  '{"plan":null,"windows":[{"label":"dia","remaining_pct":90,"resets_at":1801353600,"window_s":2592000}],"balance":null}' \
  "$(printf '%s' '{"config":{"creditUsagePercent":10,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_DAILY","start":"2027-01-01T00:00:00Z","end":"2027-01-31T00:00:00Z"}}}' | jx)"
check "type desconhecido cai para a duração (30 d = mês)" \
  '{"plan":null,"windows":[{"label":"mês","remaining_pct":90,"resets_at":1801353600,"window_s":2592000}],"balance":null}' \
  "$(printf '%s' '{"config":{"creditUsagePercent":10,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_UNSPECIFIED","start":"2027-01-01T00:00:00Z","end":"2027-01-31T00:00:00Z"}}}' | jx)"
check "prepaidBalance {} = sem saldo" "null" \
  "$(printf '%s' '{"config":{"creditUsagePercent":10,"prepaidBalance":{}}}' | jx | jq -c '.balance')"
check "management total -1000 = 10 USD" '{"plan":null,"windows":[],"balance":{"amount":10,"currency":"USD"}}' \
  "$(printf '%s' '{"managementPrepaid":{"total":{"val":"-1000"}}}' | jx)"
check "vazio: sem saída" "" "$(printf '%s' '{}' | jx)"

echo "== portabilidade (bash 3.2 / jq 1.6) =="
if grep -nE 'declare -A|mapfile|readarray|coproc|\$\{[A-Za-z_]+(\^\^|,,)\}|\|&' \
    "$ROOT/providers/xai.sh" >/dev/null; then
  fail "construção fora do bash 3.2"
else
  pass "sem construções fora do bash 3.2"
fi
if grep -nE '\b(trim|ltrim|rtrim|abs|pick|toarray|have_decnum)\b' "$ROOT/providers/xai.jq" >/dev/null; then
  fail "builtin de jq > 1.6"
else
  pass "só builtins de jq 1.6"
fi

exit $FAILED
