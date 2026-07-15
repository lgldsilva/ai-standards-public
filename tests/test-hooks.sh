#!/usr/bin/env bash
# test-hooks.sh — teste de regressão dos git hooks.
# Cobre:
#  (1) ais_load_env sob set -e não aborta o hook
#  (2) Conventional Commits / main bloqueada
#  (3) AI_STANDARDS_SKIP sozinho NÃO bypassa (precisa ALLOW + REASON)
#  (4) skip completo autorizado funciona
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

# Isolar standards.env do host (ALLOW_SKIP do usuário não vaza no teste).
export AI_STANDARDS_HOME="$T/ais-home"
mkdir -p "$AI_STANDARDS_HOME"
# standards.env vazio = ALLOW_SKIP desligado
: > "$AI_STANDARDS_HOME/standards.env"

# (1) SKIP sozinho NÃO cria commit na main (sem ALLOW)
echo x>x; git add x
AI_STANDARDS_SKIP=1 git commit -q -m "chore: init" >/dev/null 2>&1
check "SKIP sozinho NÃO bypassa (sem ALLOW)" 1 $?

# (1b) SKIP + REASON mas sem ALLOW ainda recusa
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="motivo longo o suficiente" \
  git commit -q -m "chore: init" >/dev/null 2>&1
check "SKIP+REASON sem ALLOW ainda recusa" 1 $?

# (1c) ALLOW + SKIP sem REASON recusa
echo "AI_STANDARDS_ALLOW_SKIP=1" > "$AI_STANDARDS_HOME/standards.env"
AI_STANDARDS_SKIP=1 git commit -q -m "chore: init" >/dev/null 2>&1
check "ALLOW+SKIP sem REASON recusa" 1 $?

# (1d) ALLOW + SKIP + REASON autoriza (base na main)
AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON="teste autorizado: criar base isolada" \
  git commit -q -m "chore: init" >/dev/null 2>&1
check "ALLOW+SKIP+REASON autoriza base na main" 0 $?
git rev-parse --verify -q main >/dev/null 2>&1; check "main existe após base" 0 $?

# Desliga ALLOW de novo para o resto dos testes de bloqueio
: > "$AI_STANDARDS_HOME/standards.env"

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
