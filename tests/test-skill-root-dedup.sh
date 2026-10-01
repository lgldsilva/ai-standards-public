#!/usr/bin/env bash
# test-skill-root-dedup.sh — raiz de skill co-lida não recebe link duplicado.
#
# Bug original (2026-09): o opencode lê TRÊS raízes globais de skill
# (~/.config/opencode/skills, ~/.claude/skills, ~/.agents/skills) e avisava
# "duplicate skill name" para cada nome presente em mais de uma. O sync
# replicava as mesmas skills nas três, multiplicando o scan de boot
# (macbookpro levava 12,5s; ~40k avisos acumulados). A correção mantém a raiz
# primária do opencode e limpa os links gerenciados das raízes espelho.
#
# Este teste garante que:
#   1. a raiz primária do opencode recebe os links gerenciados;
#   2. as raízes espelho (~/.claude/skills, ~/.agents/skills) NÃO os recebem;
#   3. um link gerenciado pré-existente numa raiz espelho é removido;
#   4. skills de terceiros nas raízes espelho ficam intocadas;
#   5. rodar o sync 2x é idempotente (nenhum drift).
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude/skills" "$FAKE/.agents/skills/third-party" \
         "$FAKE/.config/opencode/skills" "$FAKE/.pi/agent"
touch "$FAKE/.agents/skills/third-party/SKILL.md"

# Link gerenciado pré-existente nas raízes espelho (o que a correção remove).
ln -sfn "$AIS_HOME/skills/gitea-pr" "$FAKE/.claude/skills/gitea-pr"
ln -sfn "$AIS_HOME/skills/gitea-pr" "$FAKE/.agents/skills/gitea-pr"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" 2>&1; }

# --check relata o link de espelho sem remover.
out="$(run --check)"
echo "$out" | grep -q "managed skill link in mirror root needs removal: $FAKE/.claude/skills/gitea-pr" \
  || fail "--check não relatou link gerenciado em raiz espelho"
[ -L "$FAKE/.claude/skills/gitea-pr" ] || fail "--check removeu o link (deveria só relatar)"

run >/dev/null || fail "sync retornou erro"

# 1) raiz primária do opencode tem os links
[ -L "$FAKE/.config/opencode/skills/gitea-pr" ] \
  || fail "raiz primária do opencode não recebeu o link gerenciado"

# 2) raízes espelho não têm links gerenciados (a correção do bug)
[ -L "$FAKE/.claude/skills/gitea-pr" ] \
  && fail "raiz espelho ~/.claude/skills recebeu/manteve link gerenciado"
[ -L "$FAKE/.agents/skills/gitea-pr" ] \
  && fail "raiz espelho ~/.agents/skills recebeu/manteve link gerenciado"

# 3) terceiros nas raízes espelho intocados
[ -d "$FAKE/.agents/skills/third-party" ] || fail "diretório de terceiro foi removido"
[ -f "$FAKE/.agents/skills/third-party/SKILL.md" ] || fail "arquivo de terceiro foi removido"

# 4) idempotência: segunda passada não reporta drift de skill
out2="$(run --check)"
echo "$out2" | grep -qE "managed skill link in mirror root needs removal" \
  && fail "sync 2x ainda quer remover link de espelho (não idempotente)"

echo "✓ OK: raiz espelho deduplicada; primária do opencode linkada; idempotente"
