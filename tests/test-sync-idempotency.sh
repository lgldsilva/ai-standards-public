#!/usr/bin/env bash
# test-sync-idempotency.sh — teste de regressão.
# Bug original: upsert_block passava bloco multilinha via `awk -v`, quebrando com
# "newline in string" → o segundo sync sempre reportava drift falso.
# Este teste roda sync 2x num HOME isolado e exige que o --check final fique limpo (exit 0).
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

FAKE="$(mktemp -d)"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude" "$FAKE/.codex" "$FAKE/.gemini" "$FAKE/.pi/agent" \
         "$FAKE/.config/opencode" "$FAKE/.grok" "$FAKE/.cursor"
printf '@old-import.md\n'      > "$FAKE/.claude/CLAUDE.md"   # simula conteúdo legado
printf '# conteúdo antigo\n'   > "$FAKE/.gemini/GEMINI.md"
printf '{"instructions":"@%s/AGENTS.md"}\n' "$AIS_HOME" > "$FAKE/.pi/agent/settings.json"
printf '{"instructions":["%s/.dist/AGENTS-expanded.md"]}\n' "$AIS_HOME" > "$FAKE/.config/opencode/opencode.json"
mkdir -p "$AIS_HOME/.dist"
printf 'legacy generated content\n' > "$AIS_HOME/.dist/AGENTS-expanded.md"

SOURCE="$AIS_HOME/AGENTS.md"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >/dev/null 2>&1; }

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1) primeira aplicação
run || fail "primeiro sync retornou erro"

# 2) --check logo após apply deve estar limpo (exit 0) — o cerne da regressão
if ! HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check >/dev/null 2>&1; then
  fail "drift detectado após apply (regressão do bug awk/-v multilinha)"
fi

# 3) conteúdo legado preservado fora do bloco gerenciado
grep -q '@old-import.md' "$FAKE/.claude/CLAUDE.md" || fail "conteúdo legado do usuário foi perdido"

# 4) bloco gerenciado e symlink apontam somente para o AGENTS.md canônico.
grep -qF "$SOURCE" "$FAKE/.claude/CLAUDE.md" || fail "import do AGENTS.md ausente no CLAUDE.md"
grep -qF "$SOURCE" "$FAKE/.codex/AGENTS.md"  || fail "import do AGENTS.md ausente no AGENTS.md do codex"
[ "$(readlink "$FAKE/.grok/AGENTS.md")" = "$SOURCE" ] || fail "grok/AGENTS.md não aponta para AGENTS.md"
if [ -e "$AIS_HOME/.dist/AGENTS-expanded.md" ]; then
  fail "blob legado não foi removido"
fi

# 5) pi aponta para o AGENTS.md canônico.
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -r '.instructions' "$FAKE/.pi/agent/settings.json")" = "@$SOURCE" ] \
    || fail "pi settings.json não aponta para AGENTS.md"
  [ "$(jq -r '.instructions | join(",")' "$FAKE/.config/opencode/opencode.json")" = "$SOURCE" ] \
    || fail "opencode instructions[] não aponta somente para AGENTS.md"
fi

# 6) regra always-apply do Cursor gerada com o caminho DESTA máquina
#    (antes era um .mdc escrito à mão com path Linux hardcoded, rsync'd para o Mac)
grep -qF "$SOURCE" "$FAKE/.cursor/rules/ai-standards.mdc" || fail "regra do Cursor não aponta para AGENTS.md"

# 7) skills chegam a TODOS os roots presentes, não só a ~/.claude
for root in .claude .codex .grok .config/opencode; do
  [ -L "$FAKE/$root/skills/gitea-pr" ] \
    || fail "skill gitea-pr não chegou a ~/$root/skills (symlink ausente)"
done

# 8) agents gerados a partir do source canônico (se agents/ existir no source)
if [ -d "$AIS_HOME/agents" ]; then
  pi_agent="$FAKE/.pi/agent/agents/devops.md"
  [ -f "$pi_agent" ] || fail "agent pi devops.md não foi gerado em ~/.pi/agent/agents/"
  # frontmatter pi: tem name + description; NÃO tem model opencode (provider/model)
  grep -q '^name: devops$' "$pi_agent" || fail "agent pi sem frontmatter 'name'"
  grep -q '^description:' "$pi_agent" || fail "agent pi sem frontmatter 'description'"
  grep -q '^model:' "$pi_agent" && fail "agent pi não deveria pinar model do opencode"

  # Claude Code: subagents passaram a ser gerados (antes chegavam só a opencode/pi).
  # tools derivam de permission.edit — devops é edit:deny, git-ops é edit:allow.
  cl_devops="$FAKE/.claude/agents/devops.md"
  cl_gitops="$FAKE/.claude/agents/git-ops.md"
  [ -f "$cl_devops" ] || fail "subagent devops não foi gerado em ~/.claude/agents/"
  grep -q '^name: devops$' "$cl_devops" || fail "subagent claude sem 'name'"
  grep -q '^tools: Glob, Grep, Read, Bash$' "$cl_devops" \
    || fail "devops (edit:deny) não deveria receber Edit/Write"
  grep -q '^tools: .*Edit, Write$' "$cl_gitops" \
    || fail "git-ops (edit:allow) deveria receber Edit/Write"
  grep -q 'gpt-5.6-terra' "$cl_devops" \
    && fail "subagent claude não deveria pinar um model id do opencode"

  # opencode: symlink para o source (formato canônico = formato opencode)
  [ -L "$FAKE/.config/opencode/agents/devops.md" ] || fail "agent opencode deveria ser symlink para o source"
fi

echo "✓ OK: sync idempotente apontando para AGENTS.md, skills em todos os roots, subagents pi/claude/opencode"
