#!/usr/bin/env bash
# test-skill-symlinks.sh — teste de regressão.
#
# Bug original: `ln -sf SRC DEST` sem `-n`. Quando DEST já era um symlink para
# diretório, o ln dereferenciava o destino e criava o link DENTRO dele, gerando
# skills/<nome>/<nome> → o próprio diretório pai. Apareceu nas duas máquinas em
# 2026-07-24 (scripts/sync-agentic-stack.sh:210) e sujava o `git status` do repo
# fonte com untracked que o README mandava commitar via `git add .`.
#
# Este teste garante que:
#   1. nenhum `ln -s` do repo é feito sem `-n`;
#   2. rodar o sync 2x (o caso que dispara o bug — na 2ª vez o destino já é
#      symlink) não cria nenhum symlink dentro da árvore fonte de skills/agents.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "✗ FALHOU: $1"; exit 1; }

# --- 1) nenhum ln -s sem -n em scripts versionados -------------------------
# `ln -sfn` e `ln -snf` são aceitos; `ln -sf` sozinho não.
# Linhas de comentário são ignoradas: validate.sh/validate-go.sh documentam
# `ln -sf script .git/hooks/pre-push`, cujo destino é ARQUIVO — o -n é irrelevante.
offenders="$(grep -rnE '\bln[[:space:]]+-[a-zA-Z]*s[a-zA-Z]*[[:space:]]' \
              "$AIS_HOME/bin" "$AIS_HOME/scripts" 2>/dev/null \
            | grep -vE ':[[:space:]]*#' \
            | grep -vE '\bln[[:space:]]+-[a-zA-Z]*n' || true)"
if [ -n "$offenders" ]; then
  echo "$offenders"
  fail "ln -s sem -n encontrado (cria link DENTRO do destino quando ele já é dir/symlink)"
fi

# --- 2) sync 2x não polui a árvore fonte ------------------------------------
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude" "$FAKE/.agents" "$FAKE/.grok" "$FAKE/.codex" \
         "$FAKE/.config/opencode" "$FAKE/.pi/agent"

run() { HOME="$FAKE" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >/dev/null 2>&1; }

run || fail "primeiro sync retornou erro"
run || fail "segundo sync retornou erro"   # é a 2ª passada que dispara o bug

for tree in skills agents pi-extensions; do
  [ -d "$AIS_HOME/$tree" ] || continue
  strays="$(find "$AIS_HOME/$tree" -type l 2>/dev/null || true)"
  if [ -n "$strays" ]; then
    echo "$strays"
    fail "symlink criado dentro da árvore fonte $tree/ (regressão do ln sem -n)"
  fi
done

# O destino tem de ser um symlink para o diretório fonte — e não um diretório
# real contendo um symlink para si mesmo. Com o Claude instalado a raiz
# primária é ~/.claude/skills (o opencode também a lê; a dele fica sem link
# gerenciado, dedup contra "duplicate skill name").
dest="$FAKE/.claude/skills/gitea-pr"
[ -L "$dest" ] || fail "$dest deveria ser symlink"
[ "$(readlink "$dest")" = "$AIS_HOME/skills/gitea-pr" ] \
  || fail "$dest aponta para o lugar errado: $(readlink "$dest")"

echo "✓ OK: nenhum ln -s sem -n; sync 2x não cria symlinks recursivos na fonte"
