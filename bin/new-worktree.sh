#!/usr/bin/env bash
# new-worktree.sh — creates a worktree ALWAYS from the updated base branch.
#   new-worktree.sh <name> [prefix]
# Ex.: new-worktree.sh refresh-token feature  →  branch feature/refresh-token
set -euo pipefail

name="${1:-}"; prefix="${2:-feature}"
base="${AI_STANDARDS_BASE_BRANCH:-main}"
[ -n "$name" ] || { echo "usage: new-worktree.sh <name> [prefix]" >&2; exit 2; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "not a git repository." >&2; exit 1; }
root="$(git rev-parse --show-toplevel)"
repo="$(basename "$root")"
branch="$prefix/$name"
dest="$(dirname "$root")/${repo}-${name}"

echo "→ git fetch origin (ensuring $base is up to date)"
git -C "$root" fetch origin "$base"

# Confirm that origin/<base> exists.
git -C "$root" rev-parse --verify --quiet "origin/$base" >/dev/null \
  || { echo "origin/$base not found." >&2; exit 1; }

echo "→ creating worktree '$dest' on branch '$branch' from origin/$base"
git -C "$root" worktree add -b "$branch" "$dest" "origin/$base"

echo "✅ worktree ready:"
echo "   cd \"$dest\""
git -C "$dest" log -1 --oneline
