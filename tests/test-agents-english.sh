#!/usr/bin/env bash
# test-agents-english.sh — rosters under agents/ are English-first: the shared
# rosters ship in English (public repo); personal references (owner name, LAN,
# memory scopes) live in the private overlay, not here. Each rule file must
# carry the CRITICAS contract when it is a reviewer-class agent, and none may
# carry personal identifiers.
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "✗ FALHOU: $1"; exit 1; }
pass() { echo "  ✓ $1"; }

# 1. No personal identifiers in the public rosters (they leak into clones).
for f in "$AIS"/agents/*.md; do
  name="$(basename "$f")"
  grep -qi "luiguik\|brm1usa\|luiz\.guilherme\|gitea\.internal\|192\.168\." "$f" \
    && fail "$name carries personal identifiers (move to private overlay)"
done
pass "no personal identifiers in agents/"

# 2. Reviewer roster keeps the pedido CRITICAS contract verbatim.
grep -q 'CRITICAS: N' "$AIS/agents/reviewer.md" \
  || fail "reviewer.md lost the CRITICAS contract"
grep -q 'CRITICAS: 0' "$AIS/codex-agents/quality-analyst.toml" \
  && pass "codex quality-analyst carries CRITICAS contract" \
  || fail "codex quality-analyst lost the CRITICAS contract"

# 3. Body prose is English: heading lines must not contain Portuguese markers.
pt_re='(Você é|Regras|Output esperado|Quando invocado|Anti-padrões|Especialista em)'
bad="$(grep -El "$pt_re" "$AIS"/agents/*.md 2>/dev/null || true)"
[ -z "$bad" ] && pass "agent bodies are English" || fail "Portuguese bodies remain: $bad"

echo "✅ test-agents-english: ok"
