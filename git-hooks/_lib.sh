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

# Carrega standards.env, se existir (variáveis de Sonar/depcheck/cobertura/skip).
# AI_STANDARDS_HOME sobrescreve o path (testes e installs customizados).
# IMPORTANTE: sempre retorna 0 — sob `set -e`, terminar com um teste falso ([ -f ] && ...)
# faria a função retornar 1 e abortar o hook silenciosamente.
ais_load_env() {
  local home="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}"
  local cfg="$home/standards.env"
  # shellcheck disable=SC1090
  if [ -f "$cfg" ]; then . "$cfg"; fi
  return 0
}

# Raiz do repositório atual (top-level do worktree).
ais_repo_root() { git rev-parse --show-toplevel 2>/dev/null; }

# Escape hatch para pular um hook — SÓ com autorização explícita.
#
# AI_STANDARDS_SKIP=1 sozinho NÃO basta (agentes costumam setar isso sozinhos).
# Exige TODOS:
#   1) AI_STANDARDS_ALLOW_SKIP=1  em standards.env (opt-in humano, gitignored)
#   2) AI_STANDARDS_SKIP=1         no comando
#   3) AI_STANDARDS_SKIP_REASON    não vazio, ≥ 15 chars (auditoria)
#
# Códigos de retorno (para o hook chamar via ais_handle_skip):
#   0 = skip autorizado → hook deve sair 0 sem rodar checks
#   1 = skip NÃO pedido → rodar checks normais
#   2 = skip pedido mas NÃO autorizado → hook deve abortar (exit 1)
#
# Exemplo (humano autorizou no standards.env antes):
#   AI_STANDARDS_SKIP=1 \
#   AI_STANDARDS_SKIP_REASON="emergência: runner offline, CI validará #123" \
#   git push
#
# Agentes: NUNCA setar ALLOW_SKIP nem SKIP sem ordem explícita do usuário
# no prompt atual (não em docs genéricas). Ver core/80-ia-coding.md.
ais_skip() {
  local hook="${1:-hook}"
  local want="${AI_STANDARDS_SKIP:-0}"
  local allow="${AI_STANDARDS_ALLOW_SKIP:-0}"
  local reason="${AI_STANDARDS_SKIP_REASON:-}"

  # Nada pedido → rodar checks normais.
  if [ "$want" != "1" ] && [ "$want" != "true" ] && [ "$want" != "yes" ]; then
    return 1
  fi

  # Pediu skip sem opt-in humano no standards.env → ABORTA o git cmd.
  if [ "$allow" != "1" ] && [ "$allow" != "true" ] && [ "$allow" != "yes" ]; then
    ais_error "AI_STANDARDS_SKIP=$want recusado para '$hook'."
    ais_error "Skip só funciona se o humano autorizou no standards.env:"
    ais_error "  AI_STANDARDS_ALLOW_SKIP=1"
    ais_error "e no comando:"
    ais_error "  AI_STANDARDS_SKIP=1 AI_STANDARDS_SKIP_REASON='motivo ≥15 chars' git <cmd>"
    ais_error "Agentes NÃO podem autorizar a si mesmos. Peça ao usuário ou corrija o gate."
    return 2
  fi

  # Opt-in ok, mas falta motivo auditável → ABORTA.
  if [ "${#reason}" -lt 15 ]; then
    ais_error "AI_STANDARDS_SKIP recusado para '$hook': falta AI_STANDARDS_SKIP_REASON"
    ais_error "(mínimo 15 caracteres, descreva por que o bypass é necessário)."
    return 2
  fi

  ais_warn "SKIP AUTORIZADO em '$hook' — reason: $reason"
  ais_warn "(AI_STANDARDS_ALLOW_SKIP ativo em standards.env; use só em emergência.)"
  return 0
}

# Uso nos hooks (respeita set -e):
#   ais_handle_skip "pre-commit"   # exit 0 se skip ok; exit 1 se skip ilegal; continua se não pediu
ais_handle_skip() {
  local hook="${1:-hook}" rc
  set +e
  ais_skip "$hook"
  rc=$?
  set -e
  case "$rc" in
    0) exit 0 ;;   # autorizado
    2) exit 1 ;;   # pedido sem autorização → falha o git
    *) return 0 ;; # não pediu skip → seguir checks
  esac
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
