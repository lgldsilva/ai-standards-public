#!/usr/bin/env bash
# run.sh — roda toda a suíte de testes do ai-standards.
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
for t in "$DIR"/test-*.sh; do
  echo "▶ $(basename "$t")"
  bash "$t" || fail=1
done
echo
[ "$fail" -eq 0 ] && echo "✅ todos os testes passaram" || { echo "❌ há falhas"; exit 1; }
