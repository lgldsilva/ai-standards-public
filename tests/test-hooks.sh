#!/usr/bin/env bash
# test-hooks.sh — teste de regressão dos git hooks.
# Cobre dois bugs já corrigidos:
#  (1) ais_load_env terminava com '[ -f ] && .' → sob set -e a função retornava 1 e
#      o hook abortava silenciosamente em TODO commit (mesmo com AI_STANDARDS_SKIP=1).
#  (2) garante que commit na main é bloqueado e Conventional Commits é exigido.
# Roda os hooks de verdade num repo isolado; assere exit codes.
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
git init -q -b main
git config core.hooksPath "$AIS/git-hooks"
git config user.name t; git config user.email t@t

pass=0; fail=0
check() { # descrição  esperado_exit  exit_real
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (esperado exit $2, obteve $3)"; fail=$((fail+1)); fi
}

# (1) base com SKIP deve passar (regressão do bug do set -e em ais_load_env)
echo x>x; git add x
AI_STANDARDS_SKIP=1 git commit -q -m "chore: init" >/dev/null 2>&1; check "SKIP cria base na main" 0 $?
git rev-parse --verify -q main >/dev/null 2>&1; check "main existe após base" 0 $?

# (2) feature + Conventional Commit válido passa
git switch -q -c feature/t; echo a>a; git add a
git commit -q -m "feat(x): adicionar a" >/dev/null 2>&1; check "commit válido em feature passa" 0 $?

# (3) mensagem não-conventional é bloqueada
echo a2>>a; git add a
git commit -q -m "mensagem ruim" >/dev/null 2>&1; check "msg não-conventional bloqueada" 1 $?

# (4) commit direto na main é bloqueado
git stash -q -u 2>/dev/null; git switch -q main; echo b>b; git add b
git commit -q -m "feat(y): b" >/dev/null 2>&1; check "commit direto na main bloqueado" 1 $?

echo "  --- $pass passou, $fail falhou ---"
[ "$fail" -eq 0 ]
