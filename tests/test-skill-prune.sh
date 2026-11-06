#!/usr/bin/env bash
# test-skill-prune.sh — sync remove symlinks de skill órfãos, e só eles.
#
# Bug original (2026-09): skills apagadas/renomeadas no ai-standards ou no
# opencode-config deixaram 10–26 links mortos por raiz (~/.claude/skills,
# ~/.agents/skills, …) em todas as máquinas. O sync precisa limpar links
# mortos que apontavam para árvores gerenciadas, sem tocar em:
#   - diretórios reais (skills de terceiros, ex.: find-skills);
#   - links vivos;
#   - links mortos para alvos NÃO gerenciados (decisão do usuário).
# Também cobre o aviso de bloco ai-memory duplicado em ~/AGENTS.md.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude/skills" "$FAKE/.agents/skills/third-party"
touch "$FAKE/.agents/skills/third-party/SKILL.md"

root="$FAKE/.claude/skills"
ln -sfn "$FAKE/.config/ai-standards/skills/removed-skill" "$root/removed-skill"
ln -sfn "$FAKE/.config/opencode/skills/old-oc-skill"      "$root/old-oc-skill"
ln -sfn "$FAKE/elsewhere/not-managed"                     "$root/foreign-dead"
ln -sfn "$FAKE/.agents/skills/third-party"                "$FAKE/.agents/skills/live-link"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" 2>&1; }

# --check relata mas não altera
out="$(run --check)"
echo "$out" | grep -q "dangling skill link needs removal: $root/removed-skill" \
  || fail "--check não relatou link morto gerenciado"
[ -L "$root/removed-skill" ] || fail "--check removeu arquivo (deveria só relatar)"

run >/dev/null || fail "sync retornou erro"

[ -L "$root/removed-skill" ] && fail "link morto → ai-standards/skills não foi removido"
[ -L "$root/old-oc-skill" ]  && fail "link morto → opencode/skills não foi removido"
[ -L "$root/foreign-dead" ]  || fail "link morto NÃO gerenciado foi removido indevidamente"
[ -d "$FAKE/.agents/skills/third-party" ] || fail "diretório real de terceiro foi removido"
[ -L "$FAKE/.agents/skills/live-link" ]   || fail "link vivo foi removido"
[ -L "$root/gitea-pr" ] || fail "skill gerenciada não foi linkada"

# Aviso de bloco ai-memory duplicado em ~/AGENTS.md
printf '<!-- ai-memory:start -->\nx\n<!-- ai-memory:end -->\n' > "$FAKE/AGENTS.md"
out="$(run --check)"
echo "$out" | grep -qF "~/AGENTS.md duplicates the ai-memory block" \
  || fail "não avisou ~/AGENTS.md com bloco ai-memory"

grep -q '<!-- ai-memory:start -->' "$AIS_HOME/AGENTS.md" \
  && fail "AGENTS.md global voltou a ter o bloco gerenciado do ai-memory"

echo "✓ OK: prune remove só links mortos gerenciados; bloco ai-memory vigiado"
