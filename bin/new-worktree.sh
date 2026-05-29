#!/usr/bin/env bash
# new-worktree.sh — cria uma worktree SEMPRE a partir da main atualizada.
#   new-worktree.sh <nome> [prefixo]
# Ex.: new-worktree.sh refresh-token feature  →  branch feature/refresh-token
set -euo pipefail

name="${1:-}"; prefix="${2:-feature}"
base="${AI_STANDARDS_BASE_BRANCH:-main}"
[ -n "$name" ] || { echo "uso: new-worktree.sh <nome> [prefixo]" >&2; exit 2; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "não é um repositório git." >&2; exit 1; }
root="$(git rev-parse --show-toplevel)"
repo="$(basename "$root")"
branch="$prefix/$name"
dest="$(dirname "$root")/${repo}-${name}"

echo "→ git fetch origin (garantindo $base atualizada)"
git -C "$root" fetch origin "$base"

# Confirma que origin/<base> existe.
git -C "$root" rev-parse --verify --quiet "origin/$base" >/dev/null \
  || { echo "origin/$base não encontrada." >&2; exit 1; }

echo "→ criando worktree '$dest' na branch '$branch' a partir de origin/$base"
git -C "$root" worktree add -b "$branch" "$dest" "origin/$base"

echo "✅ worktree pronta:"
echo "   cd \"$dest\""
git -C "$dest" log -1 --oneline
