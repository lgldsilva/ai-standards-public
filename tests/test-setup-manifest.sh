#!/usr/bin/env bash
# test-setup-manifest.sh — setup/manifest and the scripts that read it:
#   1. the real manifest is well formed (kinds, fields, plugin states,
#      marketplaces declared, component VARs present in standards.env.example);
#   2. sync-plugins.sh with a fake `claude`: --check flags what is missing,
#      apply installs only that (disabled ones stay disabled), never touches
#      what exists, offline only warns, AIS_SYNC_PLUGINS=0 / no claude skip;
#   3. network-profile.sh against a local HTTP server: any HTTP answer is
#      reachable, a closed port is not; lan/partial/remote; --write-env comments
#      out the VARs of unreachable components and never overwrites standards.env.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AI_STANDARDS_HOME="$AIS_HOME"

fail() { echo "✗ FALHOU: $1"; exit 1; }
pass() { echo "  ✓ $1"; }

T="$(mktemp -d "${TMPDIR:-/tmp}/ais-manifest.XXXXXX")"
SRV_PID=""
trap '[ -n "$SRV_PID" ] && kill "$SRV_PID" 2>/dev/null; rm -rf "$T"' EXIT

# ── 1. real manifest ─────────────────────────────────────────────────────────
M="$AIS_HOME/setup/manifest"
[ -f "$M" ] || fail "setup/manifest missing"
bad=$(sed -e 's/#.*//' "$M" | awk '
  NF == 0 { next }
  $1 == "bundle"      && NF == 4 { next }
  $1 == "tool"        && (NF == 3 || (NF == 4 && $4 !~ /\//) || (NF == 5 && $4 !~ /\// && $5 ~ /^[^:\/]+:~\/[^:]+$/ && $5 !~ /\.\./)) && $3 ~ /^github:[^\/]+\/[^\/]+$/ { next }
  $1 == "step"        && NF >= 2 { next }
  $1 == "marketplace" && NF == 4 && $2 == "claude" && $4 ~ /^[^\/]+\/[^\/]+$/ { next }
  $1 == "plugin"      && NF == 4 && $2 == "claude" && $3 ~ /@/ && ($4 == "enabled" || $4 == "disabled") { next }
  $1 == "image"       && NF == 2 { next }
  $1 == "login"       && NF >= 2 { next }
  $1 == "secrets"     && NF >= 2 { next }
  $1 == "component"   && NF == 4 && $3 ~ /^https?:\/\// { next }
  { print NR": "$0 }')
[ -z "$bad" ] || fail "malformed manifest lines:
$bad"
pass "manifest: every record well formed"

markets=$(sed -e 's/#.*//' "$M" | awk '$1 == "marketplace" { print $3 }')
for p in $(sed -e 's/#.*//' "$M" | awk '$1 == "plugin" { print $3 }'); do
  printf '%s\n' "$markets" | grep -qxF "${p#*@}" || fail "plugin $p: marketplace ${p#*@} not declared"
done
pass "manifest: every plugin's marketplace is declared"

for v in $(sed -e 's/#.*//' "$M" | awk '$1 == "component" && $4 != "-" { print $4 }' | tr ',' ' '); do
  grep -q "^${v}=" "$AIS_HOME/standards.env.example" || fail "component VAR $v not in standards.env.example"
done
pass "manifest: component VARs exist in standards.env.example"

for set in $(sed -e 's/#.*//' "$M" | awk '$1 == "secrets" { $1 = ""; print }'); do
  case "$set" in secrets|crush-config|opencode-config|config) ;; *) fail "unknown secrets set '$set' (ai-auth knows secrets, crush-config, opencode-config, config)" ;; esac
done
pass "manifest: secrets sets are ones ai-auth knows"

# ── 2. sync-plugins.sh with a fake claude ────────────────────────────────────
BIN="$T/bin"; ST="$T/claude-state"; mkdir -p "$BIN" "$ST"
cat >"$BIN/claude" <<'FAKE'
#!/usr/bin/env bash
# fake claude: plugin marketplace list/add, plugin list/install/enable/disable
st="$FAKE_CLAUDE_STATE"; echo "$*" >>"$st/calls"
touch "$st/markets" "$st/plugins"
json() { awk -v f="$1" 'BEGIN { printf "[" } { printf "%s{\"%s\":\"%s\"}", (NR > 1 ? "," : ""), f, $1 } END { print "]" }' "$2"; }
case "$1 $2 ${3:-}" in
  "plugin marketplace list") json name "$st/markets" ;;
  "plugin marketplace add")  [ -z "${FAKE_OFFLINE:-}" ] || exit 1; basename "$4" >>"$st/markets" ;;
  "plugin list --json")      json id "$st/plugins" ;;
  "plugin install "*)        [ -z "${FAKE_OFFLINE:-}" ] || exit 1; echo "$3" >>"$st/plugins" ;;
  "plugin enable "*|"plugin disable "*) echo "$2 $3" >>"$st/toggles" ;;
  *) echo "fake claude: unexpected: $*" >&2; exit 2 ;;
esac
FAKE
chmod +x "$BIN/claude"
cat >"$T/manifest" <<'EOF'
marketplace claude mkt-a owner/mkt-a   # comment
marketplace claude mkt-b owner/mkt-b
plugin claude on@mkt-a  enabled
plugin claude off@mkt-b disabled
plugin claude kept@mkt-a disabled
plugin other  ignored@x enabled
EOF
echo mkt-a >"$ST/markets"; echo kept@mkt-a >"$ST/plugins"

sp() { PATH="$BIN:$PATH" FAKE_CLAUDE_STATE="$ST" AIS_MANIFEST="$T/manifest" "$AIS_HOME/bin/sync-plugins.sh" "$@" 2>&1; }

out=$(sp --check); rc=$?
[ "$rc" -eq 1 ] || fail "--check with missing plugins: rc=$rc (want 1)
$out"
printf '%s' "$out" | grep -q "marketplace mkt-b missing" || fail "--check did not flag mkt-b"
printf '%s' "$out" | grep -q "on@mkt-a missing"          || fail "--check did not flag on@mkt-a"
printf '%s' "$out" | grep -q "ignored@x" && fail "non-claude plugin line was read"
grep -qE "install|add" "$ST/calls" && fail "--check changed something: $(cat "$ST/calls")"
pass "sync-plugins --check: flags missing, changes nothing (rc 1)"

out=$(sp --dry-run); rc=$?
[ "$rc" -eq 0 ] || fail "--dry-run rc=$rc"
grep -qE "install|add" "$ST/calls" && fail "--dry-run changed something"
pass "sync-plugins --dry-run: changes nothing"

: >"$ST/calls"
out=$(sp); rc=$?
[ "$rc" -eq 0 ] || fail "apply rc=$rc
$out"
grep -qx "plugin marketplace add owner/mkt-b" "$ST/calls"  || fail "mkt-b not added: $(cat "$ST/calls")"
grep -q  "plugin marketplace add owner/mkt-a" "$ST/calls"  && fail "existing mkt-a re-added"
grep -qx "plugin install on@mkt-a --scope user" "$ST/calls"  || fail "on@mkt-a not installed"
grep -qx "plugin install off@mkt-b --scope user" "$ST/calls" || fail "off@mkt-b not installed"
grep -q  "kept@mkt-a" "$ST/calls" && fail "existing kept@mkt-a was touched"
grep -qx "disable off@mkt-b" "$ST/toggles" || fail "off@mkt-b not disabled after install"
grep -qx "enable on@mkt-a" "$ST/toggles"   || fail "on@mkt-a not enabled after install"
pass "sync-plugins apply: installs only what is missing, applies initial state"

out=$(sp --check); rc=$?
[ "$rc" -eq 0 ] || fail "--check after apply: rc=$rc
$out"
pass "sync-plugins: idempotent (--check clean after apply)"

printf 'plugin claude new@mkt-a enabled\n' >>"$T/manifest"
out=$(FAKE_OFFLINE=1 sp); rc=$?
[ "$rc" -eq 0 ] || fail "offline apply must not fail the sync: rc=$rc"
printf '%s' "$out" | grep -q "could not install new@mkt-a" || fail "offline: no warning
$out"
pass "sync-plugins offline: warns, rc 0"

out=$(AIS_SYNC_PLUGINS=0 sp --check); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "AIS_SYNC_PLUGINS=0" || fail "AIS_SYNC_PLUGINS=0 not honored"
out=$(PATH="/usr/bin:/bin" FAKE_CLAUDE_STATE="$ST" AIS_MANIFEST="$T/manifest" "$AIS_HOME/bin/sync-plugins.sh" --check 2>&1); rc=$?
[ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "claude not installed" || fail "missing claude not skipped: rc=$rc $out"
pass "sync-plugins: skips with AIS_SYNC_PLUGINS=0 and without claude"

# sync-agents.sh wires it in: same mode, missing plugin → drift (rc 1) in --check
FH="$T/home"; mkdir -p "$FH"
printf 'plugin claude extra@mkt-a enabled\n' >>"$T/manifest"; : >"$ST/calls"
out=$(HOME="$FH" PATH="$BIN:$PATH" FAKE_CLAUDE_STATE="$ST" AIS_MANIFEST="$T/manifest" \
  "$AIS_HOME/bin/sync-agents.sh" --check 2>&1); rc=$?
grep -q "plugin list --json" "$ST/calls" || fail "sync-agents did not run sync-plugins"
grep -qE "install|add" "$ST/calls" && fail "sync-agents --check installed plugins"
printf '%s' "$out" | grep -q "extra@mkt-a missing" || fail "sync-agents --check hid the plugin drift"
[ "$rc" -eq 1 ] || fail "sync-agents --check with plugin drift: rc=$rc (want 1)"
pass "sync-agents --check runs sync-plugins and reports its drift"

# ── 3. network-profile.sh against a local server ─────────────────────────────
command -v python3 >/dev/null 2>&1 || { echo "  · python3 absent — skipping network-profile cases"; exit 0; }
cat >"$T/srv.py" <<'EOF'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(401 if self.path.startswith("/auth") else 200); self.end_headers()
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1], "w").write(str(s.server_port)); s.serve_forever()
EOF
python3 -I "$T/srv.py" "$T/port" & SRV_PID=$!
for _ in $(seq 1 50); do [ -s "$T/port" ] && break; sleep 0.1; done
P=$(cat "$T/port" 2>/dev/null) || fail "test server did not start"
DEAD=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')

cat >"$T/env.example" <<'EOF'
UP_URL="http://up"
UP_TOKEN=""
DOWN_URL="http://down"
KEEP="1"
EOF
np() { AIS_MANIFEST="$T/net" AIS_NETWORK_STATE="$T/state" AIS_STANDARDS_ENV="$T/standards.env" \
  AIS_STANDARDS_ENV_EXAMPLE="$T/env.example" AIS_PROBE_TIMEOUT=2 "$AIS_HOME/bin/network-profile.sh" "$@" 2>&1; }

printf 'component up   http://127.0.0.1:%s/x     UP_URL,UP_TOKEN\ncomponent auth http://127.0.0.1:%s/auth  -\ncomponent down http://127.0.0.1:%s/      DOWN_URL\n' "$P" "$P" "$DEAD" >"$T/net"
out=$(np --write-env); rc=$?
[ "$rc" -eq 0 ] || fail "network-profile rc=$rc
$out"
printf '%s' "$out" | grep -qx "up reachable"     || fail "200 not reachable: $out"
printf '%s' "$out" | grep -qx "auth reachable"   || fail "401 not reachable: $out"
printf '%s' "$out" | grep -qx "down unreachable" || fail "closed port reachable: $out"
printf '%s' "$out" | grep -qx "profile: partial" || fail "mixed result is not partial: $out"
pass "network-profile: HTTP 200/401 reachable, closed port not, profile partial"

grep -qx 'UP_URL="http://up"' "$T/standards.env" && grep -qx 'UP_TOKEN=""' "$T/standards.env" \
  || fail "reachable VARs not kept: $(cat "$T/standards.env")"
grep -q '^DOWN_URL=' "$T/standards.env" && fail "unreachable DOWN_URL kept active"
grep -q '^# down unreachable.*DOWN_URL="http://down"' "$T/standards.env" || fail "DOWN_URL not commented out"
grep -qx 'KEEP="1"' "$T/standards.env" || fail "unrelated VAR lost"
perm=$(stat -c '%a' "$T/standards.env" 2>/dev/null || stat -f '%Lp' "$T/standards.env")
[ "$perm" = 600 ] || fail "standards.env mode $perm (want 600)"
pass "network-profile --write-env: comments out unreachable VARs only, mode 600"

echo 'MINE=1' >"$T/standards.env"
out=$(np --write-env)
[ "$(cat "$T/standards.env")" = "MINE=1" ] || fail "existing standards.env overwritten"
printf '%s' "$out" | grep -q "exists" || fail "no notice for existing standards.env"
pass "network-profile --write-env: never overwrites standards.env"

out=$(np --cached)
printf '%s' "$out" | grep -qx "profile: partial" || fail "--cached lost the saved result: $out"
pass "network-profile --cached: prints the saved result"

printf 'component up http://127.0.0.1:%s/ -\n' "$P" >"$T/net"
np | grep -qx "profile: lan" || fail "all reachable is not lan"
printf 'component down http://127.0.0.1:%s/ -\n' "$DEAD" >"$T/net"
np | grep -qx "profile: remote" || fail "none reachable is not remote"
pass "network-profile: lan when all answer, remote when none"

echo "✅ test-setup-manifest: ok"
