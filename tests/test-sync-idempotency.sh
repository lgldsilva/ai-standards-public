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

BLOB="$AIS_HOME/.dist/AGENTS-expanded.md"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" >/dev/null 2>&1; }

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1) primeira aplicação
run || fail "primeiro sync retornou erro"

# 2) --check logo após apply deve estar limpo (exit 0) — o cerne da regressão
if ! HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check >/dev/null 2>&1; then
  fail "drift detectado após apply (regressão do bug awk/-v multilinha)"
fi

# 3) conteúdo legado preservado fora do bloco gerenciado
grep -q '@old-import.md' "$FAKE/.claude/CLAUDE.md" || fail "conteúdo legado do usuário foi perdido"

# 4) bloco gerenciado presente e apontando para o blob expandido (não o AGENTS.md cru)
grep -qF "$BLOB" "$FAKE/.claude/CLAUDE.md" || fail "import do blob ausente no CLAUDE.md"
grep -qF "$BLOB" "$FAKE/.codex/AGENTS.md"  || fail "import do blob ausente no AGENTS.md do codex"
[ "$(readlink "$FAKE/.grok/AGENTS.md")" = "$BLOB" ] || fail "grok/AGENTS.md não aponta para o blob"

# 5) o blob carrega de fato as regras — não basta o caminho estar certo.
# Este é o teste que prova que core/ E ref/ chegam aos harnesses que não seguem
# links markdown (Grok, Crush): o princípio 7 manda usar semidx antes de grep,
# e ref/90-semidx.md só chega se estiver inline.
[ -f "$BLOB" ] || fail "blob não foi gerado em $BLOB"
grep -q 'Mutation testing' "$BLOB" || fail "blob sem core/50-testes.md (regra de mutation testing)"
grep -q 'Conventional Commits' "$BLOB" || fail "blob sem core/30-git-workflow.md"
grep -qi 'semidx' "$BLOB" || fail "blob sem ref/90-semidx.md — ref/ não está sendo inlinado"
grep -q 'Spring Boot' "$BLOB" || fail "blob sem stacks/java.md — stacks/ não está sendo inlinado"

# 5b) o marcador ais:blob=exclude tira runbooks de operação do blob. Sem isso,
# ref/85 + ref/86 somam ~21 KB (~5k tokens) em TODA sessão de TODO harness, sem
# que nenhuma regra dependa deles.
for doc in "$AIS_HOME"/ref/*.md "$AIS_HOME"/core/*.md "$AIS_HOME"/stacks/*.md; do
  [ -f "$doc" ] || continue
  head -10 "$doc" | grep -qF 'ais:blob=exclude' || continue
  marker="$(sed -n '1p' "$doc")"
  grep -qF "$marker" "$BLOB" \
    && fail "$(basename "$doc") tem ais:blob=exclude mas entrou no blob"
done
grep -q 'ais:blob=exclude' "$BLOB" && fail "marcador de exclusão vazou para dentro do blob"

# 6) pi passou a receber o blob, não o AGENTS.md cru (índice de 5.9 KB)
if command -v jq >/dev/null 2>&1; then
  [ "$(jq -r '.instructions' "$FAKE/.pi/agent/settings.json")" = "@$BLOB" ] \
    || fail "pi settings.json não aponta para o blob"
fi

# 7) regra always-apply do Cursor gerada com o caminho DESTA máquina
#    (antes era um .mdc escrito à mão com path Linux hardcoded, rsync'd para o Mac)
grep -qF "$BLOB" "$FAKE/.cursor/rules/ai-standards.mdc" || fail "regra do Cursor não aponta para o blob"

# 8) skills chegam a TODOS os roots presentes, não só a ~/.claude
for root in .claude .codex .grok .config/opencode; do
  [ -L "$FAKE/$root/skills/gitea-pr" ] \
    || fail "skill gitea-pr não chegou a ~/$root/skills (symlink ausente)"
done

# 9) agents gerados a partir do source canônico (se agents/ existir no source)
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

echo "✓ OK: sync idempotente, blob com core/ref/stacks, skills em todos os roots, subagents pi/claude/opencode"
