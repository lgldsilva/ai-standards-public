#!/usr/bin/env bash
# test-harness-wiring.sh — what each harness gets beyond the instruction file.
#
# Original problem (2026-10), found by auditing three hosts:
#  - Codex listed manual-only skills: disable-model-invocation is Claude-only.
#  - pi, Kimi and Crush had no managed skills: ~/.agents/skills holds none because
#    OpenCode co-reads it, and nothing else fed their roots.
#  - ~/.codex/agents was unmanaged: one host kept a stale roster with a worktree bug.
#  - The bypass guard ran only in Claude and Codex.
#  - sync-agentic-stack step 6d overwrote per-host fields of the remote pi settings.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$AIS_HOME/agent-hooks/guard-hook-bypass.py"
fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1. Codex's manual-only switch mirrors the Claude one, both ways.
for d in "$AIS_HOME"/skills/*/; do
  name="$(basename "$d")"; yaml="$d/agents/openai.yaml"
  if grep -q '^disable-model-invocation: true' "$d/SKILL.md"; then
    grep -q 'allow_implicit_invocation: false' "$yaml" 2>/dev/null \
      || fail "$name é manual, mas o Codex ainda pode invocá-la implicitamente"
  elif [ -f "$yaml" ] && grep -q 'allow_implicit_invocation: false' "$yaml"; then
    fail "$name é automática no Claude e manual no Codex"
  fi
done

# 2. Sync on a home with every harness present.
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
H="$FAKE/home"
mkdir -p "$H/.claude" "$H/.codex/agents" "$H/.gemini/config" "$H/.gemini/antigravity-cli" "$H/.cursor" "$H/.pi/agent" \
         "$H/.kimi-code" "$H/.config/crush" "$H/.agents/skills/third-party" "$H/.agents/rules" "$H/.zcode/cli"
printf '# RTK - Rust Token Killer (Google Antigravity)\n' > "$H/.agents/rules/antigravity-rtk-rules.md"
printf '{}\n' > "$H/.pi/agent/settings.json"
touch "$H/.agents/skills/third-party/SKILL.md"
echo 'name = "my-own"' > "$H/.codex/agents/my-own.toml"
cat > "$H/.gemini/settings.json" <<'J'
{"hooks":{"BeforeTool":[{"matcher":"","hooks":[{"type":"command","command":"other-gemini-hook"}]}]}}
J
cat > "$H/.cursor/hooks.json" <<'J'
{"version":1,"hooks":{"preToolUse":[{"type":"command","command":"other-cursor-hook","matcher":""}]}}
J
cat > "$H/.zcode/cli/config.json" <<'J'
{"mcp":{"servers":{"aimem":{"type":"http","url":"https://x.example/mcp"}}},"hooks":{"enabled":true,"events":{"PreToolUse":[{"hooks":[{"type":"process","command":"/bin/aimem","args":["hook"],"enabled":true,"timeoutMs":10000}]}]}}}
J

run_sync() { HOME="$H" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" >"$FAKE/out" 2>&1; }
run_sync || { cat "$FAKE/out"; fail "sync falhou"; }

for root in .pi/agent/skills .kimi-code/skills .config/crush/skills; do
  [ -e "$H/$root/gitea-pr/SKILL.md" ] || fail "$root não recebeu as skills"
done
[ -e "$H/.agents/skills/gitea-pr" ] && fail "~/.agents/skills duplicaria as skills para pi e Crush"
[ -e "$H/.agents/skills/third-party" ] || fail "skill de terceiros foi removida"

# 3. Codex roster is deployed from the repo; agents of other origins stay.
for f in "$AIS_HOME"/codex-agents/*.toml; do
  cmp -s "$f" "$H/.codex/agents/$(basename "$f")" || fail "$(basename "$f") difere do repo"
done
[ -e "$H/.codex/agents/my-own.toml" ] || fail "agent próprio do Codex foi apagado"
grep -q 'worktree add' "$AIS_HOME"/codex-agents/*.toml && fail "roster do Codex ensina worktree à mão"

# 4. Guard wiring for Gemini and Cursor, keeping foreign hooks.
g="$H/.gemini/settings.json"
jq -e '.hooks.BeforeTool[] | select(.hooks[].command | contains("guard-hook-bypass.py --exit2"))
       | select(.matcher == "run_shell_command|write_file|replace")
       | select(.hooks[0].timeout >= 1000)' "$g" >/dev/null \
  || fail "guard ausente no Gemini, ou timeout em segundos (Gemini usa ms)"
jq -e '.hooks.BeforeTool[] | select(.hooks[].command == "other-gemini-hook")' "$g" >/dev/null \
  || fail "hook alheio do Gemini sumiu"
c="$H/.cursor/hooks.json"
jq -e '.version == 1 and any(.hooks.preToolUse[];
         (.command | contains("guard-hook-bypass.py --exit2")) and .matcher == "Shell|Write")' "$c" >/dev/null \
  || fail "guard ausente no Cursor"
jq -e 'any(.hooks.preToolUse[]; .command == "other-cursor-hook")' "$c" >/dev/null \
  || fail "hook alheio do Cursor sumiu"
# ZCode: entrada gerenciada (process + matcher) sem tocar hook/MCP alheios.
z="$H/.zcode/cli/config.json"
jq -e '.hooks.enabled == true and (.hooks.events.PreToolUse[]
         | select(any(.hooks[]?; ([(.command // "")] + (.args // [])) | join(" ") | contains("guard-hook-bypass.py")))
         | .matcher == "Bash|Edit|Write|MultiEdit")' "$z" >/dev/null \
  || fail "guard ausente no ZCode, ou matcher/process errados"
jq -e 'any(.hooks.events.PreToolUse[].hooks[]; .command == "/bin/aimem")' "$z" >/dev/null \
  || fail "hook alheio do ZCode sumiu"
jq -e '.mcp.servers.aimem.url == "https://x.example/mcp"' "$z" >/dev/null \
  || fail "MCP alheio do ZCode sumiu"

# Antigravity (agy): plugin ai-standards + skills.json + limpeza de RTK legado.
ap="$H/.gemini/config/plugins/ai-standards"
[ -f "$ap/plugin.json" ] || fail "agy: plugin.json ausente"
[ "$(readlink "$ap/rules/AGENTS.md")" = "$AIS_HOME/AGENTS.md" ] || fail "agy: rules/AGENTS.md não aponta para AGENTS.md"
jq -e '.["ai-standards-guard"].PreToolUse[0].hooks[0].command | contains("guard-hook-bypass.py --antigravity")' "$ap/hooks.json" >/dev/null \
  || fail "agy: guard-hook ausente em plugin hooks.json"
[ -f "$ap/agents/devops.md" ] || fail "agy: subagent devops ausente"
[ -e "$ap/agents/explorer.md" ] && fail "agy: explorer deveria ser pulado"
jq -e --arg s "$AIS_HOME/skills" --arg a "$H/.agents/skills" \
  'any(.entries[]; .path == $s) and any(.entries[]; .path == $a)' "$H/.gemini/config/skills.json" >/dev/null \
  || fail "agy: skills.json não registra ai-standards/skills e ~/.agents/skills"
[ -e "$H/.agents/rules/antigravity-rtk-rules.md" ] && fail "agy: regra RTK legada deveria ter sido removida"

run_sync --check || { cat "$FAKE/out"; fail "--check acusou drift após o sync"; }

# 5. --exit2 blocks with the reason on stderr, for each harness's tool names.
blocked() {
  local out rc
  out="$(printf '%s' "$1" | python3 "$GUARD" --exit2 2>&1 >/dev/null)"; rc=$?
  [ "$rc" -eq 2 ] || fail "guard deveria bloquear ($rc): $1"
  case "$out" in *ai-standards:*) ;; *) fail "bloqueio sem motivo no stderr: $1" ;; esac
}
allowed() {
  printf '%s' "$1" | python3 "$GUARD" --exit2 >/dev/null 2>&1 || fail "guard bloqueou indevidamente: $1"
}
blocked '{"tool_name":"Shell","tool_input":{"command":"git commit --no-verify -m x"}}'
blocked '{"tool_name":"run_shell_command","tool_input":{"command":"AI_STANDARDS_SKIP=1 git push"}}'
blocked '{"tool_name":"write_file","tool_input":{"file_path":"/x/standards.env","content":"AI_STANDARDS_ALLOW_SKIP=1"}}'
blocked '{"tool_name":"replace","tool_input":{"file_path":"/x/standards.env","new_string":"AI_STANDARDS_ALLOW_SKIP=1"}}'
blocked '{"tool_name":"Write","tool_input":{"path":"/x/standards.env","contents":"AI_STANDARDS_ALLOW_SKIP=1"}}'
allowed '{"tool_name":"Shell","tool_input":{"command":"git status"}}'
allowed '{"tool_name":"write_file","tool_input":{"file_path":"/x/notes.md","content":"AI_STANDARDS_ALLOW_SKIP=1"}}'
allowed 'not json'

# 6. Selective merge: the source wins except on per-host keys.
cat > "$FAKE/local.json" <<'J'
{"theme":"dark","defaultModel":"new","defaultThinkingLevel":"high","packages":["a"]}
J
cat > "$FAKE/remote.json" <<'J'
{"theme":"light","defaultModel":"old","defaultThinkingLevel":"off","packages":["b"],"deviceId":"r1"}
J
python3 "$AIS_HOME/scripts/merge-config-union.py" --keys "" --keep-remote defaultThinkingLevel,packages,deviceId \
  "$FAKE/local.json" "$FAKE/remote.json" "$FAKE/out.json" >/dev/null || fail "merge falhou"
jq -e '.theme == "dark" and .defaultModel == "new" and .defaultThinkingLevel == "off"
       and .packages == ["b"] and .deviceId == "r1"' "$FAKE/out.json" >/dev/null \
  || fail "--keep-remote não preservou os campos por host: $(cat "$FAKE/out.json")"
python3 "$AIS_HOME/scripts/merge-config-union.py" --keys "" --keep-remote deviceId \
  "$FAKE/local.json" "$FAKE/missing.json" "$FAKE/out2.json" >/dev/null || fail "merge sem remoto falhou"
cmp -s <(jq -S . "$FAKE/local.json") <(jq -S . "$FAKE/out2.json") || fail "sem remoto deveria valer a fonte"

echo "✓ OK: skills por harness, roster do Codex, guard em Gemini, Cursor e ZCode, merge por host"
