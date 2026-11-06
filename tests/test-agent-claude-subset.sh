#!/usr/bin/env bash
# test-agent-claude-subset.sh — Claude Code only gets the roster agents that add
# domain knowledge, each with a model tier, and legacy RTK wiring is removed.
#
# Original problem (2026-10): agents without `model:` inherited Opus, so the
# "fast, cheap" explorer was neither; explorer/oracle/implementer/reviewer competed
# with Explore/Plan/general-purpose and /code-review (2 of 26 delegations used the
# roster). RTK.md was imported in every session with nothing actionable in it.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
transformer="$AIS_HOME/scripts/opencode-agent-transform.py"
fail() { echo "✗ FALHOU: $1"; exit 1; }

model_of() { python3 "$transformer" --target claude "$AIS_HOME/agents/$1.md" | sed -n 's/^model: *//p' | tr -d '"'; }
[ "$(model_of librarian)" = haiku ]  || fail "librarian deveria usar haiku"
[ "$(model_of devops)" = sonnet ]    || fail "devops deveria usar sonnet"
[ "$(model_of git-ops)" = sonnet ]   || fail "git-ops deveria usar sonnet"
[ "$(model_of tester)" = sonnet ]    || fail "tester deveria usar sonnet"
[ -z "$(model_of security)" ]        || fail "security deveria herdar o modelo da sessão"

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
H="$FAKE/home"
mkdir -p "$H/.claude/agents" "$H/.codex" "$H/.pi/agent"
printf '{}\n' > "$H/.pi/agent/settings.json"

# Legacy deploys: unchanged generated copy goes away; a customized file stays.
python3 "$transformer" --target claude "$AIS_HOME/agents/explorer.md" > "$H/.claude/agents/explorer.md"
echo "minha versão" > "$H/.claude/agents/oracle.md"
echo "agente de terceiros" > "$H/.claude/agents/foreign.md"

# Legacy RTK wiring from `rtk init` and earlier syncs.
printf '# Prefs\n\n@RTK.md\n' > "$H/.claude/CLAUDE.md"
printf '# RTK - Rust Token Killer\nold\n' > "$H/.claude/RTK.md"
printf '@%s/.codex/RTK.md\n\nkeep me\n' "$H" > "$H/.codex/AGENTS.md"
printf 'notas pessoais sobre rtk\n' > "$H/.codex/RTK.md"

HOME="$H" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" >"$FAKE/out" 2>&1 \
  || { cat "$FAKE/out"; fail "sync falhou"; }

for a in devops git-ops librarian security tester; do
  [ -s "$H/.claude/agents/$a.md" ] || fail "$a deveria existir no Claude"
done
for a in implementer reviewer explorer; do
  [ -e "$H/.claude/agents/$a.md" ] && fail "$a não deveria existir no Claude"
done
[ "$(cat "$H/.claude/agents/oracle.md")" = "minha versão" ] || fail "cópia customizada foi apagada"
[ -e "$H/.claude/agents/foreign.md" ] || fail "agent de terceiros foi apagado"
[ -s "$H/.pi/agent/agents/explorer.md" ] || fail "pi deveria manter o roster completo"

grep -q 'RTK' "$H/.claude/CLAUDE.md" && fail "import do RTK continuou no CLAUDE.md"
grep -q '# Prefs' "$H/.claude/CLAUDE.md" || fail "conteúdo do usuário sumiu do CLAUDE.md"
[ -e "$H/.claude/RTK.md" ] && fail "RTK.md gerado continuou no ~/.claude"
grep -q 'RTK' "$H/.codex/AGENTS.md" && fail "import do RTK continuou no AGENTS.md do codex"
grep -q 'keep me' "$H/.codex/AGENTS.md" || fail "conteúdo do usuário sumiu do AGENTS.md do codex"
[ -e "$H/.codex/RTK.md" ] || fail "RTK.md não gerado pelo sync foi apagado"

# Idempotent, and --check agrees.
HOME="$H" AI_STANDARDS_HOME="$AIS_HOME" "$AIS_HOME/bin/sync-agents.sh" --check >"$FAKE/check" 2>&1 \
  || { cat "$FAKE/check"; fail "--check acusou drift após o sync"; }

echo "✓ OK: subset do Claude com model tier, cópias customizadas preservadas, RTK removido"
