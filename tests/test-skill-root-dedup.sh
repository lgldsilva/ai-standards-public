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
# Bug seguinte (2026-10): com isso ~/.claude/skills virou espelho e o Claude
# Code, que só lê essa raiz, ficou sem nenhuma skill do repo. Com o Claude
# instalado, ~/.claude/skills é a primária (o opencode também a lê) e
# ~/.config/opencode/skills vira espelho.
#
# Este teste garante que:
#   1. com Claude: ~/.claude/skills recebe os links gerenciados;
#   2. as raízes espelho (~/.config/opencode/skills, ~/.agents/skills) NÃO os recebem;
#   3. um link gerenciado pré-existente numa raiz espelho é removido;
#   4. skills de terceiros nas raízes espelho ficam intocadas;
#   5. rodar o sync 2x é idempotente (nenhum drift);
#   6. sem Claude: a raiz do opencode volta a ser a primária.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude/skills" "$FAKE/.agents/skills/third-party" \
         "$FAKE/.config/opencode/skills" "$FAKE/.pi/agent"
touch "$FAKE/.agents/skills/third-party/SKILL.md"

# Links de terceiros relativos na raiz espelho do opencode (o repo opencode-config
# commita links relativos): nunca podem ser tratados como gerenciados.
mkdir -p "$FAKE/.config/opencode/my-skills/foo" "$FAKE/.config/opencode/skills/real-oc"
ln -sfn ../my-skills/foo "$FAKE/.config/opencode/skills/foo"
ln -sfn real-oc "$FAKE/.config/opencode/skills/alias-oc"

# Link gerenciado pré-existente nas raízes espelho (o que a correção remove).
ln -sfn "$AIS_HOME/skills/gitea-pr" "$FAKE/.config/opencode/skills/gitea-pr"
ln -sfn "$AIS_HOME/skills/gitea-pr" "$FAKE/.agents/skills/gitea-pr"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" "$@" 2>&1; }

# --check relata o link de espelho sem remover.
out="$(run --check)"
echo "$out" | grep -q "managed skill link in mirror root needs removal: $FAKE/.config/opencode/skills/gitea-pr" \
  || fail "--check não relatou link gerenciado em raiz espelho"
[ -L "$FAKE/.config/opencode/skills/gitea-pr" ] || fail "--check removeu o link (deveria só relatar)"

run >/dev/null || fail "sync retornou erro"

# 1) com Claude, ~/.claude/skills é a primária (o Claude só lê essa raiz)
[ -L "$FAKE/.claude/skills/gitea-pr" ] \
  || fail "~/.claude/skills não recebeu o link gerenciado"

# 2) raízes espelho não têm links gerenciados
[ -L "$FAKE/.config/opencode/skills/gitea-pr" ] \
  && fail "raiz espelho ~/.config/opencode/skills recebeu/manteve link gerenciado"
[ -L "$FAKE/.agents/skills/gitea-pr" ] \
  && fail "raiz espelho ~/.agents/skills recebeu/manteve link gerenciado"

echo "$out" | grep -q "needs removal: $FAKE/.config/opencode/skills/foo" \
  && fail "--check marcou link relativo de terceiro (../my-skills/foo) como gerenciado"
[ -L "$FAKE/.config/opencode/skills/foo" ] || fail "link relativo de terceiro na raiz espelho foi removido"
[ -L "$FAKE/.config/opencode/skills/alias-oc" ] || fail "link para dentro da própria raiz espelho foi removido"

# 3) terceiros nas raízes espelho intocados
[ -d "$FAKE/.agents/skills/third-party" ] || fail "diretório de terceiro foi removido"
[ -f "$FAKE/.agents/skills/third-party/SKILL.md" ] || fail "arquivo de terceiro foi removido"

# 4) idempotência: segunda passada não reporta drift de skill
out2="$(run --check)"
echo "$out2" | grep -qE "managed skill link in mirror root needs removal" \
  && fail "sync 2x ainda quer remover link de espelho (não idempotente)"

# 5) sem Claude, a raiz do opencode volta a ser a primária
rm -rf "$FAKE/.claude"
run >/dev/null || fail "sync sem Claude retornou erro"
[ -L "$FAKE/.config/opencode/skills/gitea-pr" ] \
  || fail "sem Claude, a raiz do opencode não recebeu o link gerenciado"
[ -e "$FAKE/.claude" ] && fail "sync criou ~/.claude sem o Claude instalado"

echo "✓ OK: ~/.claude/skills primária com Claude; espelhos deduplicados; opencode primário sem Claude; idempotente"
