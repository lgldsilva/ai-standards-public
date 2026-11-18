#!/usr/bin/env bash
# test-guard-hook-bypass.sh — o guard do Claude pede o humano antes de qualquer
# bypass dos git hooks, não atrapalha comandos comuns, e o sync o liga uma vez.
#
# Motivo (2026-10): os git hooks garantem "nada direto na main" e os gates, mas
# um agente em auto mode podia contorná-los com AI_STANDARDS_SKIP, --no-verify
# ou core.hooksPath sem nenhum humano no circuito (core/30 §7 exige autorização
# explícita na sessão).
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$AIS_HOME/agent-hooks/guard-hook-bypass.py"

fail() { echo "✗ FALHOU: $1"; exit 1; }

decide() {  # TOOL JSON_TOOL_INPUT → "ask" ou vazio
  jq -cn --arg t "$1" --argjson i "$2" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i}' \
    | python3 "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null
}
decide_deny() {  # como decide, no modo Codex (--deny) → "deny" ou vazio
  jq -cn --arg t "$1" --argjson i "$2" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:$i}' \
    | python3 "$GUARD" --deny | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null
}
bash_cmd() { jq -cn --arg c "$1" '{command:$c}'; }
patch_cmd() { jq -cn --arg c "$1" '{command:$c}'; }
PATCH_ON=$'*** Begin Patch\n*** Update File: /h/.config/ai-standards/standards.env\n@@\n-AI_STANDARDS_ALLOW_SKIP=0\n+AI_STANDARDS_ALLOW_SKIP=1\n*** End Patch'
PATCH_OFF=$'*** Begin Patch\n*** Update File: /h/.config/ai-standards/standards.env\n@@\n-AI_STANDARDS_ALLOW_SKIP=1\n+AI_STANDARDS_ALLOW_SKIP=0\n*** End Patch'
PATCH_OTHER=$'*** Begin Patch\n*** Add File: /h/notes.md\n+AI_STANDARDS_ALLOW_SKIP=1\n*** End Patch'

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

# 6. apply_patch (Codex) só pede quando habilita ALLOW_SKIP em standards.env
[ "$(decide apply_patch "$(patch_cmd "$PATCH_ON")")" = ask ] || fail "apply_patch habilitando ALLOW_SKIP não pediu o humano"
[ -z "$(decide apply_patch "$(patch_cmd "$PATCH_OFF")")" ] || fail "apply_patch desligando ALLOW_SKIP não deveria pedir"
[ -z "$(decide apply_patch "$(patch_cmd "$PATCH_OTHER")")" ] || fail "apply_patch em arquivo que não é standards.env não deveria pedir"

# 7. Modo Codex (--deny): mesmos casos, decisão "deny" (Codex não implementa "ask")
for c in 'git commit --no-verify -m x' 'AI_STANDARDS_SKIP=1 git push' 'git -c core.hooksPath=/dev/null commit -m x'; do
  [ "$(decide_deny Bash "$(bash_cmd "$c")")" = deny ] || fail "--deny não negou: $c"
done
[ -z "$(decide_deny Bash "$(bash_cmd 'git commit -m "feat: add x"')")" ] || fail "--deny: falso positivo em comando comum"
[ "$(decide_deny apply_patch "$(patch_cmd "$PATCH_ON")")" = deny ] || fail "--deny não negou apply_patch habilitando ALLOW_SKIP"
[ -z "$(decide_deny apply_patch "$(patch_cmd "$PATCH_OTHER")")" ] || fail "--deny: falso positivo em apply_patch"

# 8. Sync liga o Codex (~/.codex/hooks.json) com --deny. Preserva o hook do ai-memory
#    que já existe no arquivo real, e cria o arquivo quando ele não existe.
mkdir -p "$FAKE/.codex"
cat > "$FAKE/.codex/hooks.json" <<'EOF'
{"hooks":{"PreToolUse":[
  {"matcher":"","hooks":[{"type":"command","command":"/usr/bin/ai-memory hook --event pre-tool-use --agent codex"}]}
]}}
EOF
run >/dev/null || fail "sync com ~/.codex retornou erro"
H="$FAKE/.codex/hooks.json"
jq -e '.hooks.PreToolUse[] | select(.hooks[].command | contains("ai-memory hook --event pre-tool-use"))' "$H" >/dev/null \
  || fail "hook alheio do Codex (ai-memory) foi removido"
[ "$(jq '[.hooks.PreToolUse[] | select(.hooks[].command | contains("guard-hook-bypass.py"))] | length' "$H")" = 1 ] \
  || fail "esperava exatamente 1 entrada do guard no Codex"
jq -e '.hooks.PreToolUse[] | select(.hooks[].command | endswith("guard-hook-bypass.py --deny"))' "$H" >/dev/null \
  || fail "entrada do Codex sem --deny"
out="$(run --check)"
echo "$out" | grep -q 'codex/guard-hook: PreToolUse hook already wired' \
  || fail "Codex: segunda passada não está idempotente"

FAKE2="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE" "$FAKE2"' EXIT
mkdir -p "$FAKE2/.codex"
HOME="$FAKE2" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >/dev/null 2>&1 || fail "sync sem hooks.json retornou erro"
[ "$(jq '[.hooks.PreToolUse[]? | select(.hooks[].command | contains("guard-hook-bypass.py"))] | length' "$FAKE2/.codex/hooks.json")" = 1 ] \
  || fail "sync não criou ~/.codex/hooks.json com o guard"

# 9. pi e OpenCode: o sync liga a extensão/plugin que chamam o mesmo guard
FAKE3="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE" "$FAKE2" "$FAKE3"' EXIT
mkdir -p "$FAKE3/.pi/agent" "$FAKE3/.config/opencode"
HOME="$FAKE3" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >/dev/null 2>&1 || fail "sync com pi/opencode retornou erro"
[ "$(readlink "$FAKE3/.pi/agent/extensions/guard-hook-bypass")" = "$AIS_HOME/pi-extensions/guard-hook-bypass" ] \
  || fail "sync não ligou a extensão do pi"
[ -f "$FAKE3/.pi/agent/extensions/guard-hook-bypass/guard-bridge.ts" ] \
  || fail "guard-bridge.ts não resolve pela extensão do pi"
[ "$(readlink "$FAKE3/.config/opencode/plugins/ai-standards-guard")" = "$AIS_HOME/agent-hooks/opencode-guard" ] \
  || fail "sync não ligou o plugin do OpenCode"
[ -f "$FAKE3/.config/opencode/plugins/ai-standards-guard/guard-bridge.ts" ] \
  || fail "guard-bridge.ts não resolve pelo plugin do OpenCode"
out="$(HOME="$FAKE3" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check 2>&1)"
echo "$out" | grep -q 'opencode/guard-hook up to date' || fail "OpenCode: segunda passada não está idempotente"

# 10. Antigravity (--antigravity): payload toolCall camelCase → decision "force_ask"
agy_decide() {
  printf '%s' "$1" | python3 "$GUARD" --antigravity | jq -r '.decision // empty' 2>/dev/null
}
[ "$(agy_decide '{"toolCall":{"id":"t1","name":"run_command","args":{"CommandLine":"git commit --no-verify -m x"}}}')" = force_ask ] \
  || fail "--antigravity não retornou force_ask para run_command --no-verify"
[ "$(agy_decide '{"toolCall":{"id":"t2","name":"write_file","args":{"Path":"/x/standards.env","Content":"AI_STANDARDS_ALLOW_SKIP=1"}}}')" = force_ask ] \
  || fail "--antigravity não retornou force_ask para write_file em standards.env"
[ "$(agy_decide '{"toolCall":{"id":"t3","name":"edit_file","args":{"Path":"/x/standards.env","Replacement":"AI_STANDARDS_ALLOW_SKIP=1"}}}')" = force_ask ] \
  || fail "--antigravity não retornou force_ask para edit_file em standards.env"
[ -z "$(agy_decide '{"toolCall":{"id":"t4","name":"run_command","args":{"CommandLine":"git status"}}}')" ] \
  || fail "--antigravity: falso positivo em git status"

echo "✓ OK: guard pede o humano nos bypasses (Claude), nega (Codex, --deny) e força ask (Antigravity); apply_patch coberto; sync liga 1 entrada por harness (incl. pi, OpenCode e Antigravity) e é idempotente"
