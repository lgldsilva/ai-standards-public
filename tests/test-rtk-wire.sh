#!/usr/bin/env bash
# test-rtk-wire.sh — bin/rtk-wire.sh with a fake rtk and fake harness CLIs:
#   1. rtk absent → nothing runs, exit 0;
#   2. each installed harness gets its `rtk init -g --hook-only --auto-patch`
#      line, absent ones are skipped, Claude Code always (its config may come
#      before the CLI);
#   3. Codex: `rtk hook codex` added once to ~/.codex/hooks.json as a Bash
#      PreToolUse entry, other hooks kept, a rerun adds nothing;
#   4. one failing init does not stop the others, and the exit code says so.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
W="$AIS_HOME/bin/rtk-wire.sh"

fail() { echo "✗ FALHOU: $1"; exit 1; }
pass() { echo "  ✓ $1"; }

T="$(mktemp -d "${TMPDIR:-/tmp}/ais-rtk-wire.XXXXXX")"
trap 'rm -rf "$T"' EXIT
BIN="$T/bin"; mkdir -p "$BIN"
# wrappers, not symlinks: on Windows (Git Bash) ln copies the .exe, which then
# cannot find its DLLs under `env -i`
for c in cat mkdir mv grep sed; do
  printf '#!/bin/sh
exec "%s" "$@"
' "$(command -v "$c")" >"$BIN/$c"; chmod 755 "$BIN/$c"
done
# python3 as a wrapper around a *runnable* interpreter: on Windows the
# python3 on PATH is often a Store stub (cannot be linked or run)
PY=""
for c in python3 python; do
  command -v "$c" >/dev/null 2>&1 && "$c" -c "" >/dev/null 2>&1 && PY="$(command -v "$c")" && break
done
[ -n "$PY" ] || { echo "✗ sem python utilizável no teste"; exit 1; }
printf '#!/bin/sh
exec "%s" "$@"
' "$PY" >"$BIN/python3"; chmod 755 "$BIN/python3"
fake() { printf '#!/bin/sh\nexit 0\n' >"$BIN/$1"; chmod 755 "$BIN/$1"; }
run() { env -i HOME="$T/home" PATH="$BIN" "$BASH" "$W" 2>&1; }
mkdir -p "$T/home"

# ── 1. no rtk ────────────────────────────────────────────────────────────────
out=$(run) || fail "exit code without rtk: $out"
grep -q "rtk ausente" <<<"$out" || fail "no message without rtk: $out"
pass "rtk ausente: nada roda, exit 0"

# ── 2. per harness ───────────────────────────────────────────────────────────
cat >"$BIN/rtk" <<EOF
#!/bin/sh
echo "\$*" >>"$T/calls"
case " \$* " in *" \${RTK_FAIL_ON:-none} "*) exit 1 ;; esac
exit 0
EOF
chmod 755 "$BIN/rtk"
fake cursor-agent; fake pi; fake opencode; fake codex; fake agy
out=$(run) || fail "wiring failed: $out"
calls=$(cat "$T/calls")
for want in "init -g --hook-only --auto-patch" \
            "init -g --hook-only --auto-patch --agent cursor" \
            "init -g --hook-only --auto-patch --agent pi" \
            "init -g --hook-only --auto-patch --opencode"; do
  grep -qxF -- "$want" <<<"$calls" || fail "missing call '$want': $calls"
done
grep -q -- "--gemini" <<<"$calls" && fail "gemini wired without the gemini CLI: $calls"
grep -q "gemini ausente" <<<"$out" || fail "no skip message for gemini: $out"
pass "cada harness instalado recebe o seu rtk init; ausente é pulado"

# ── 3. codex hooks.json ──────────────────────────────────────────────────────
H="$T/home/.codex/hooks.json"
count() { "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); print(sum(1 for e in d["hooks"].get("PreToolUse",[]) for h in e.get("hooks",[]) if h.get("command")=="rtk hook codex"))' "$H"; }
[ "$(count)" = 1 ] || fail "codex hook not added once: $(cat "$H")"
"$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); e=[e for e in d["hooks"]["PreToolUse"] if e["hooks"][0]["command"]=="rtk hook codex"][0]; assert e["matcher"]=="Bash", e' "$H" \
  || fail "codex hook matcher is not Bash"
cat >"$H" <<'EOF'
{"hooks": {"SessionStart": [{"matcher": "", "hooks": [{"type": "command", "command": "keep-me"}]}],
           "PreToolUse": [{"matcher": "", "hooks": [{"type": "command", "command": "other"}]}]}}
EOF
run >/dev/null; run >/dev/null
[ "$(count)" = 1 ] || fail "rerun duplicated the codex hook: $(cat "$H")"
grep -q keep-me "$H" && grep -q '"other"' "$H" || fail "other hooks lost: $(cat "$H")"
pass "codex: rtk hook codex entra uma vez em hooks.json, sem perder os outros hooks"

# ── 3b. agy hooks.json ───────────────────────────────────────────────────────
AH="$T/home/.gemini/config/hooks.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); e=d["rtk"]["PreToolUse"][0]; assert e["matcher"]=="run_command" and e["hooks"][0]["command"]=="rtk hook antigravity", d' "$AH" \
  || fail "agy: rtk hook antigravity ausente ou errado: $(cat "$AH")"
cat >"$AH" <<'EOF'
{"ai-memory": {"PreToolUse": [{"matcher": "", "hooks": [{"type": "command", "command": "ai-memory"}]}]}}
EOF
run >/dev/null; run >/dev/null
grep -q '"ai-memory"' "$AH" && grep -q '"rtk hook antigravity"' "$AH" || fail "agy: hooks.json perdeu ai-memory ou rtk"
pass "agy: rtk hook antigravity entra em hooks.json, sem perder os outros hooks"

# ── 4. one failure ───────────────────────────────────────────────────────────
: >"$T/calls"
if out=$(env -i HOME="$T/home" PATH="$BIN" RTK_FAIL_ON=pi "$BASH" "$W" 2>&1); then
  fail "a failing init still exited 0: $out"
fi
grep -q "rtk init para pi falhou" <<<"$out" || fail "no failure message: $out"
grep -q -- "--opencode" "$T/calls" || fail "a failure stopped the next harness"
pass "falha num harness não para os outros e sai com erro"

echo "✅ test-rtk-wire: ok"
