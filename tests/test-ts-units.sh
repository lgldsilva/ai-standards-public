#!/usr/bin/env bash
# test-ts-units.sh — runs the TypeScript unit tests (*.test.ts) of the statusline
# pi extensions and agent-hooks bridges with node's built-in runner and type stripping (node >= 22.6).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ! command -v node >/dev/null 2>&1; then
  echo "  ✗ node not found (needed for *.test.ts)"; exit 1
fi
mapfile -t files < <(cd "$ROOT" && find statusline pi-extensions agent-hooks -name '*.test.ts' -not -path '*/node_modules/*' | sort)
[ "${#files[@]}" -gt 0 ] || { echo "  ✗ no *.test.ts found"; exit 1; }
cd "$ROOT" && node --test --test-reporter=dot "${files[@]}" && echo "  ✓ ${#files[@]} TypeScript test files"
