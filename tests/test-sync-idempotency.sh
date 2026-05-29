#!/usr/bin/env bash
# test-sync-idempotency.sh — teste de regressão.
# Bug original: upsert_block passava bloco multilinha via `awk -v`, quebrando com
# "newline in string" → o segundo sync sempre reportava drift falso.
# Este teste roda sync 2x num HOME isolado e exige que o --check final fique limpo (exit 0).
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

FAKE="$(mktemp -d)"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/.claude" "$FAKE/.codex" "$FAKE/.gemini"
printf '@old-import.md\n'      > "$FAKE/.claude/CLAUDE.md"   # simula conteúdo legado
printf '# conteúdo antigo\n'   > "$FAKE/.gemini/GEMINI.md"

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
# 4) bloco gerenciado presente e apontando para a fonte
grep -q "$AIS_HOME/AGENTS.md" "$FAKE/.claude/CLAUDE.md" || fail "import da fonte ausente no CLAUDE.md"

echo "✓ OK: sync idempotente, bloco gerenciado correto, conteúdo do usuário preservado"
