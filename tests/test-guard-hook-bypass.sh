#!/usr/bin/env bash
# test-guard-hook-bypass.sh — o guard do Claude pede o humano antes de qualquer
# bypass dos git hooks, não atrapalha comandos comuns, e o sync o liga uma vez.
#
# Motivo (2026-10): os git hooks garantem "nada direto na main" e os gates, mas
# um agente em auto mode podia contorná-los com AI_STANDARDS_SKIP, --no-verify
# ou core.hooksPath sem nenhum humano no circuito (core/30 §7 exige autorização
# explícita na sessão).
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$AIS_HOME/agent-hooks/guard-hook-bypass.py"

fail() { echo "✗ FALHOU: $1"; exit 1; }

decide() {  # TOOL JSON_TOOL_INPUT → "ask" ou vazio
  jq -cn --arg t "$1" --argjson i "$2" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i}' \
    | python3 "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null
}
bash_cmd() { jq -cn --arg c "$1" '{command:$c}'; }

# 1. Bypasses → ask
for c in \
  'AI_STANDARDS_SKIP=1 git push' \
  'export AI_STANDARDS_ALLOW_SKIP=1' \
  'AI_STANDARDS_SKIP_REASON="runner offline" git commit -m x' \
  'echo AI_STANDARDS_ALLOW_SKIP=1 >> ~/.config/ai-standards/standards.env' \
  'git commit --no-verify -m "x"' \
  'git push --no-verify origin feat' \
  'git commit -n -m x' \
  'git -C repo commit -anm x' \
  'git -c core.hooksPath=/dev/null commit -m x' \
  'git config --global core.hooksPath /tmp/none' \
  'cd repo && git commit --no-verify'; do
  [ "$(decide Bash "$(bash_cmd "$c")")" = ask ] || fail "não pediu o humano para: $c"
done

# 2. Comandos comuns → nada
for c in \
  'git commit -m "feat: add x"' \
  'git commit --amend --no-edit' \
  'git log -n 5' \
  'git push -u origin feat' \
  'grep -rn AI_STANDARDS_SKIP core/' \
  'git config --get user.email' \
  'ls -n /tmp'; do
  [ -z "$(decide Bash "$(bash_cmd "$c")")" ] || fail "falso positivo em: $c"
done

# 3. Edit/Write em standards.env
[ "$(decide Edit '{"file_path":"/h/.config/ai-standards/standards.env","old_string":"x","new_string":"AI_STANDARDS_ALLOW_SKIP=1"}')" = ask ] \
  || fail "Edit habilitando ALLOW_SKIP não pediu o humano"
[ "$(decide Write '{"file_path":"/h/.config/ai-standards/standards.env","content":"AI_STANDARDS_ALLOW_SKIP=\"1\"\n"}')" = ask ] \
  || fail "Write habilitando ALLOW_SKIP não pediu o humano"
[ "$(decide MultiEdit '{"file_path":"/h/standards.env","edits":[{"old_string":"a","new_string":"AI_STANDARDS_ALLOW_SKIP=1"}]}')" = ask ] \
  || fail "MultiEdit habilitando ALLOW_SKIP não pediu o humano"
[ -z "$(decide Edit '{"file_path":"/h/standards.env","old_string":"x","new_string":"AI_STANDARDS_ALLOW_SKIP=0"}')" ] \
  || fail "desligar ALLOW_SKIP não deveria pedir"
[ -z "$(decide Write '{"file_path":"/h/notes.md","content":"AI_STANDARDS_ALLOW_SKIP=1"}')" ] \
  || fail "arquivo que não é standards.env não deveria pedir"

# 4. Entrada inválida → sai 0 sem decisão (guard quebrado não trava o Bash)
out="$(printf 'not json' | python3 "$GUARD")"; rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] || fail "entrada inválida deveria passar (rc=$rc out=$out)"

# 5. Sync liga uma entrada, preserva hooks alheios, é idempotente e troca a obsoleta
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude"
cat > "$FAKE/.claude/settings.json" <<'EOF'
{"hooks":{"PreToolUse":[
  {"matcher":"Bash","hooks":[{"type":"command","command":"rtk hook claude"}]},
  {"matcher":"Bash","hooks":[{"type":"command","command":"python3 /old/path/agent-hooks/guard-hook-bypass.py"}]}
]}}
EOF
run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" 2>&1; }
run >/dev/null || fail "sync retornou erro"
S="$FAKE/.claude/settings.json"
[ "$(jq '[.hooks.PreToolUse[] | select(.hooks[].command | contains("guard-hook-bypass.py"))] | length' "$S")" = 1 ] \
  || fail "esperava exatamente 1 entrada do guard"
[ "$(jq -r '.hooks.PreToolUse[] | select(.hooks[].command | contains("guard-hook-bypass.py")) | .hooks[0].command' "$S")" = "python3 $AIS_HOME/agent-hooks/guard-hook-bypass.py" ] \
  || fail "entrada obsoleta do guard não foi substituída"
jq -e '.hooks.PreToolUse[] | select(.hooks[].command == "rtk hook claude")' "$S" >/dev/null \
  || fail "hook alheio (rtk) foi removido"
out="$(run --check)"   # captura antes: grep -q + pipefail daria SIGPIPE no sync
echo "$out" | grep -q 'claude/guard-hook: PreToolUse hook already wired' \
  || fail "segunda passada não está idempotente"

echo "✓ OK: guard pede o humano nos bypasses, sem falsos positivos; sync liga 1 entrada e é idempotente"
