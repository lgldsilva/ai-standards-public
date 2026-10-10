#!/usr/bin/env bash
# test-agent-transform.sh — subagents canônicos geram arquivos válidos, e um
# transform quebrado nunca vira arquivo vazio.
#
# Bug original (2026-10): o `---` que fecha o frontmatter ficou colado na linha
# anterior (`  edit: deny---`) em 9 agents. O transform falhava ("no YAML
# frontmatter found"), o sync gravava saída vazia em ~/.claude/agents/*.md e
# passava a relatar "up to date" para sempre: 7 subagents sumiram do Claude.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
transformer="$AIS_HOME/scripts/opencode-agent-transform.py"

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1. Todo agent canônico transforma para cada alvo, com frontmatter fechado.
for f in "$AIS_HOME"/agents/*.md; do
  grep -qE '.---[[:space:]]*$' "$f" && fail "$(basename "$f"): '---' colado no fim de uma linha"
  for target in claude pi; do
    out="$(python3 "$transformer" --target "$target" "$f" 2>&1)" \
      || fail "$(basename "$f") → $target: $out"
    [ "$(printf '%s\n' "$out" | head -1)" = "---" ] || fail "$(basename "$f") → $target: sem frontmatter"
    printf '%s\n' "$out" | grep -q '^name: ' || fail "$(basename "$f") → $target: sem name"
  done
done

# 2. Agent quebrado: sync relata a falha e não sobrescreve o destino.
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
SRC="$FAKE/ais"
mkdir -p "$SRC" "$FAKE/home/.claude/agents"
tar -C "$AIS_HOME" --exclude=.git -cf - . | tar -C "$SRC" -xf -
printf -- '---\ndescription: broken\nmode: subagent---\n\nbody\n' > "$SRC/agents/broken.md"
echo "conteúdo anterior" > "$FAKE/home/.claude/agents/broken.md"

out="$(HOME="$FAKE/home" AI_STANDARDS_HOME="$SRC" "$SRC/bin/sync-agents.sh" 2>&1)"
echo "$out" | grep -q 'agent:broken → claude transform FAILED' \
  || fail "sync não relatou o transform quebrado"
[ "$(cat "$FAKE/home/.claude/agents/broken.md")" = "conteúdo anterior" ] \
  || fail "sync sobrescreveu o destino com saída de transform quebrado"
[ -s "$FAKE/home/.claude/agents/oracle.md" ] || fail "agent válido não foi gerado"

echo "✓ OK: agents transformam; transform quebrado não apaga destino"
