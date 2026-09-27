#!/usr/bin/env bash
# test-spec-init.sh — cobre bin/spec-init.sh sem depender da CLI `specify`.
#
# O que importa provar (o resto é `specify init`, que é upstream):
#   1. semeia a constitution quando ela é o template EM BRANCO do upstream;
#   2. NÃO sobrescreve uma constitution que alguém escreveu de verdade;
#   3. instala extensions.yml e é idempotente (--check limpo depois do apply);
#   4. NÃO pisa num extensions.yml de terceiros.
set -uo pipefail
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPEC_INIT="$AIS_HOME/bin/spec-init.sh"

pass=0; failed=0
ok()   { echo "  ✓ $1"; pass=$((pass+1)); }
fail() { echo "  ✗ $1"; failed=$((failed+1)); }

command -v specify >/dev/null 2>&1 || {
  echo "  · specify CLI ausente — pulando test-spec-init.sh"; exit 0; }

T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT

# Projeto com .specify/ já existente: spec-init não deve chamar `specify init`,
# só semear a constitution e instalar os hooks.
new_project() {
  local p="$T/$1"; mkdir -p "$p/.specify/memory"; ( cd "$p" && git init -q . ); echo "$p"
}

# --- 1) constitution em branco é semeada ------------------------------------
P="$(new_project blank)"
printf '# [PROJECT_NAME] Constitution\n\n### [PRINCIPLE_1_NAME]\n' > "$P/.specify/memory/constitution.md"
"$SPEC_INIT" "$P" >/dev/null 2>&1
grep -q '\[PRINCIPLE_1_NAME\]' "$P/.specify/memory/constitution.md" \
  && fail "constitution em branco não foi semeada" \
  || ok "constitution em branco foi semeada a partir do template"
grep -q 'Test-First, red before green' "$P/.specify/memory/constitution.md" \
  && ok "constitution semeada traz as regras do ai-standards" \
  || fail "constitution semeada sem o conteúdo do ai-standards"

# --- 2) extensions.yml instalado e idempotente ------------------------------
grep -q 'before_implement' "$P/.specify/extensions.yml" 2>/dev/null \
  && ok "extensions.yml instalado com o hook before_implement" \
  || fail "extensions.yml não foi instalado"
if "$SPEC_INIT" --check "$P" >/dev/null 2>&1; then
  ok "--check limpo após apply (idempotente)"
else
  fail "drift detectado logo após o apply"
fi

# --- 3) constitution autoral é preservada -----------------------------------
P2="$(new_project authored)"
printf '# Minha Constitution\n\n### I. Regra do projeto\nConteúdo autoral.\n' \
  > "$P2/.specify/memory/constitution.md"
before="$(cat "$P2/.specify/memory/constitution.md")"
"$SPEC_INIT" "$P2" >/dev/null 2>&1
[ "$before" = "$(cat "$P2/.specify/memory/constitution.md")" ] \
  && ok "constitution autoral preservada" \
  || fail "constitution autoral foi sobrescrita"

# --- 4) extensions.yml de terceiros não é pisado ----------------------------
P3="$(new_project foreign)"
printf 'hooks:\n  before_plan:\n    - extension: outra-coisa\n      command: x.y\n' \
  > "$P3/.specify/extensions.yml"
before="$(cat "$P3/.specify/extensions.yml")"
"$SPEC_INIT" "$P3" >/dev/null 2>&1
[ "$before" = "$(cat "$P3/.specify/extensions.yml")" ] \
  && ok "extensions.yml de terceiros preservado (merge é manual)" \
  || fail "extensions.yml de terceiros foi sobrescrito"

# --- 5) --check sinaliza drift em projeto virgem ----------------------------
P4="$(new_project virgin)"
if "$SPEC_INIT" --check "$P4" >/dev/null 2>&1; then
  fail "--check deveria sinalizar drift em projeto sem constitution/hooks"
else
  ok "--check sinaliza drift em projeto virgem"
fi
# ...e --check não pode ter escrito nada
[ -f "$P4/.specify/extensions.yml" ] \
  && fail "--check escreveu extensions.yml (deveria ser read-only)" \
  || ok "--check não escreveu nada"

echo "  --- $pass passed, $failed failed ---"
[ "$failed" -eq 0 ]
