#!/usr/bin/env bash
# test-docs-integrity.sh — the always-loaded entry point stays small and the docs
# only point at things that exist.
#
# Original problem (2026-10): AGENTS.md grew to 9.6 KB, 53% of it index tables,
# while only 2 of 236 Claude transcripts ever opened core/. Docs also cited
# skills and files that no longer exist (self-learning, ref/90-semidx.md).
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAX_AGENTS_BYTES=3072

fail() { echo "✗ FALHOU: $1"; exit 1; }

# 1. AGENTS.md is paid on every session of every harness.
size="$(wc -c < "$AIS_HOME/AGENTS.md")"
[ "$size" -le "$MAX_AGENTS_BYTES" ] \
  || fail "AGENTS.md tem $size bytes (limite $MAX_AGENTS_BYTES): regra detalhada vai para core/ ou ref/"

# 2. Rules that must be in context without opening core/.
# (forge-neutral: the issue rule is worded generically in AGENTS.md — 'one issue
# on that repo's forge' — so adopters of any forge carry the same rule.)
for rule in 'Conventional Commits' 'no-verify' 'issue on that repo' 'regression test' '📐' 'NOSONAR'; do
  grep -qF "$rule" "$AIS_HOME/AGENTS.md" || fail "AGENTS.md perdeu a regra: $rule"
done

# 3. Every ~/.config/ai-standards/<path> cited in our own docs must exist.
# Vendored upstream snapshots are not ours to rewrite.
broken=""
while IFS= read -r doc; do
  while IFS= read -r ref; do
    path="${ref#\~/.config/ai-standards/}"
    path="${path%%#*}"
    path="${path%/}"
    case "$path" in ''|*'<'*|*'*'*|*'…'*|*'...'*) continue ;; esac
    [ "$path" = standards.env ] && continue   # gitignored, created by bootstrap
    [ -e "$AIS_HOME/$path" ] || broken="$broken\n  ${doc#"$AIS_HOME"/}: $path"
  done < <(grep -oE '~/\.config/ai-standards/[A-Za-z0-9_./#-]+' "$doc" | sed -E 's/[.]+$//' | sort -u)
done < <(find "$AIS_HOME" -name '*.md' -not -path '*/.git/*' -not -path '*/references/sources/*' -not -path '*/vercel-react-best-practices/*')
[ -z "$broken" ] || fail "referências quebradas:$(printf '%b' "$broken")"

# 4. Roster and skills must not point at things only one harness has, unqualified.
if grep -rnE '`self-learning` skill|self-learning. skill' "$AIS_HOME/core" >/dev/null; then
  fail "core/ cita a skill self-learning, que não existe em nenhuma raiz"
fi

# 5. git-ops must follow core/30: worktrees from origin/main, branch feature/<slug>.
gitops="$AIS_HOME/agents/git-ops.md"
if grep -nE 'worktree add .* main([^a-z]|$)' "$gitops" | grep -qv 'origin/main'; then
  fail "git-ops cria worktree do main local, não de origin/main"
fi
grep -qE '`feat/' "$gitops" && fail "git-ops usa feat/; core/30 define feature/<slug>"

echo "✓ OK: AGENTS.md ≤ ${MAX_AGENTS_BYTES} bytes, regras presentes, sem referências quebradas"
