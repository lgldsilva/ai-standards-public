#!/usr/bin/env bash
# test-agent-transform.sh — subagents canônicos geram arquivos válidos, e um
# transform quebrado nunca vira arquivo vazio.
#
# Bug original (2026-10): o `---` que fecha o frontmatter ficou colado na linha
# anterior (`  edit: deny---`) em 9 agents. O transform falhava ("no YAML
# frontmatter found"), o sync gravava saída vazia em ~/.claude/agents/*.md e
# passava a relatar "up to date" para sempre: 7 subagents sumiram do Claude.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
transformer="$AIS_HOME/scripts/opencode-agent-transform.py"

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1. Todo agent canônico transforma para cada alvo, com frontmatter fechado.
for f in "$AIS_HOME"/agents/*.md; do
  # Frontmatter abre e fecha com '---' sozinho na linha, antes de qualquer '---'
  # colado (um '----' de régua horizontal no corpo continua permitido).
  awk 'NR==1 { if ($0 != "---") exit 1; next }
       /^---[[:space:]]*$/ { ok=1; exit }
       /.---[[:space:]]*$/ { exit 1 }
       END { exit !ok }' "$f" || fail "$(basename "$f"): frontmatter sem '---' de fechamento em linha própria"
  for target in claude pi zcode antigravity; do
    out="$(python3 "$transformer" --target "$target" "$f" 2>&1)" \
      || fail "$(basename "$f") → $target: $out"
    [ "$(printf '%s\n' "$out" | head -1)" = "---" ] || fail "$(basename "$f") → $target: sem frontmatter"
    printf '%s\n' "$out" | grep -q '^name: ' || fail "$(basename "$f") → $target: sem name"
  done
done

# 1b. ZCode: injectAgentsMd sempre presente; model nunca pinnado (ids de account
# do ZCode variam por plano — o subagent herda o default da sessão).
zc="$(python3 "$transformer" --target zcode "$AIS_HOME/agents/devops.md")" \
  || fail "devops → zcode: transform falhou"
printf '%s\n' "$zc" | grep -q '^injectAgentsMd: true$' || fail "zcode: sem injectAgentsMd: true"
printf '%s\n' "$zc" | grep -q '^model:' && fail "zcode: não deveria pinar model"
printf '%s\n' "$zc" | grep -q '^tools:' && fail "zcode: não deveria ter tools (sem equivalente no ZCode)"

# 1c. Antigravity: subagent: true, mainAgent: false, tools nativos.
agy_out="$(python3 "$transformer" --target antigravity "$AIS_HOME/agents/devops.md")" \
  || fail "devops → antigravity: transform falhou"
printf '%s\n' "$agy_out" | grep -q '^subagent: true$' || fail "antigravity: sem subagent: true"
printf '%s\n' "$agy_out" | grep -q '^mainAgent: false$' || fail "antigravity: sem mainAgent: false"
printf '%s\n' "$agy_out" | grep -q '^tools: \[read_file,' || fail "antigravity: sem tools nativos"

# 2. Agent quebrado: sync relata a falha e não sobrescreve o destino.
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
SRC="$FAKE/ais"
mkdir -p "$SRC" "$FAKE/home/.claude/agents"
tar -C "$AIS_HOME" --exclude=.git -cf - . | tar -C "$SRC" -xf -
printf -- '---\ndescription: broken\nmode: subagent---\n\nbody\n' > "$SRC/agents/broken.md"
echo "conteúdo anterior" > "$FAKE/home/.claude/agents/broken.md"

out="$(HOME="$FAKE/home" AI_STANDARDS_HOME="$SRC" "$SRC/bin/sync-agents.sh" 2>&1)"; rc=$?
[ $rc -eq 2 ] || fail "sync com transform quebrado deveria sair 2 (saiu $rc)"
echo "$out" | grep -q 'agent:broken → claude transform FAILED' \
  || fail "sync não relatou o transform quebrado"
[ "$(cat "$FAKE/home/.claude/agents/broken.md")" = "conteúdo anterior" ] \
  || fail "sync sobrescreveu o destino com saída de transform quebrado"
[ -s "$FAKE/home/.claude/agents/devops.md" ] || fail "agent válido não foi gerado"

# Régua horizontal no corpo não é confundida com delimitador.
printf -- '---\ndescription: ok\n---\n\ntexto\n\n----\n' > "$FAKE/hr.md"
awk 'NR==1 { if ($0 != "---") exit 1; next } /^---[[:space:]]*$/ { ok=1; exit } /.---[[:space:]]*$/ { exit 1 } END { exit !ok }' "$FAKE/hr.md" \
  || fail "régua '----' no corpo foi rejeitada"

echo "✓ OK: agents transformam; transform quebrado não apaga destino e sai 2"
