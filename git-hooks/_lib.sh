#!/usr/bin/env bash
# _lib.sh — funções compartilhadas pelos git hooks do ai-standards.
# NÃO é um hook; é "sourced" pelos hooks (pre-commit, pre-push, commit-msg).

# Cores (desativadas se não for TTY)
if [ -t 2 ]; then
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_DIM=$'\033[2m'; C_RST=$'\033[0m'
else
  C_RED=''; C_YEL=''; C_GRN=''; C_DIM=''; C_RST=''
fi

ais_info()  { printf '%s[ai-standards]%s %s\n'      "$C_DIM" "$C_RST" "$*" >&2; }
ais_warn()  { printf '%s[ai-standards]%s ⚠️  %s\n'  "$C_YEL" "$C_RST" "$*" >&2; }
ais_error() { printf '%s[ai-standards]%s ❌ %s\n'   "$C_RED" "$C_RST" "$*" >&2; }
ais_ok()    { printf '%s[ai-standards]%s ✅ %s\n'   "$C_GRN" "$C_RST" "$*" >&2; }

# Carrega standards.env, se existir (variáveis de Sonar/depcheck/cobertura).
# IMPORTANTE: sempre retorna 0 — sob `set -e`, terminar com um teste falso ([ -f ] && ...)
# faria a função retornar 1 e abortar o hook silenciosamente.
ais_load_env() {
  local cfg="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}/standards.env"
  # shellcheck disable=SC1090
  if [ -f "$cfg" ]; then . "$cfg"; fi
  return 0
}

# Raiz do repositório atual (top-level do worktree).
ais_repo_root() { git rev-parse --show-toplevel 2>/dev/null; }

# Permite pular os checks via env (escape hatch consciente).
#   AI_STANDARDS_SKIP=1 git commit ...
ais_skip() {
  if [ "${AI_STANDARDS_SKIP:-0}" = "1" ]; then
    ais_warn "AI_STANDARDS_SKIP=1 — pulando verificação de '$1'."
    return 0
  fi
  return 1
}

# Encadeia o hook LOCAL do projeto, se existir.
# Procura, nesta ordem: .husky/<nome>, .git/hooks/<nome>.local, scripts/hooks/<nome>.
# Como core.hooksPath global substitui .git/hooks, isto preserva hooks de projeto.
ais_chain_local() {
  local hook_name="$1"; shift
  local root; root="$(ais_repo_root)" || return 0
  local candidate
  for candidate in \
    "$root/.husky/$hook_name" \
    "$root/.git/hooks/$hook_name.local" \
    "$root/scripts/hooks/$hook_name"; do
    if [ -x "$candidate" ]; then
      ais_info "encadeando hook local: ${candidate#"$root"/}"
      "$candidate" "$@" || return $?
      return 0
    fi
  done
  return 0
}

# True se um comando existe.
ais_has() { command -v "$1" >/dev/null 2>&1; }
