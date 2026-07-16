#!/usr/bin/env bash
# sync-agents.sh — propaga a fonte única (ai-standards) para cada agente presente.
# Idempotente. Só toca no que existe. macOS + Linux (+ Git Bash/WSL).
#   --check     só reporta drift (exit 1 se algo desatualizado); não altera nada
#   --dry-run   mostra o que mudaria, sem escrever
set -uo pipefail

AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
AGENTS_FILE="$AIS_HOME/AGENTS.md"
BEGIN="<!-- BEGIN ai-standards (gerado por sync-agents.sh — NÃO EDITE; fonte: $AIS_HOME) -->"
END="<!-- END ai-standards -->"
IMPORT_LINE="@$AGENTS_FILE"

MODE="apply"; [ "${1:-}" = "--check" ] && MODE="check"; [ "${1:-}" = "--dry-run" ] && MODE="dry"
DRIFT=0

c_g=$'\033[32m'; c_y=$'\033[33m'; c_d=$'\033[2m'; c_r=$'\033[0m'; [ -t 1 ] || { c_g=''; c_y=''; c_d=''; c_r=''; }
ok()   { printf '  %s✓%s %s\n' "$c_g" "$c_r" "$*"; }
skip() { printf '  %s·%s %s\n' "$c_d" "$c_r" "$*"; }
chg()  { printf '  %s~%s %s\n' "$c_y" "$c_r" "$*"; DRIFT=1; }

# Gera o "blob" de instruções (para agentes que não importam, ex.: Gemini):
# concatena AGENTS.md + core/*.md (essencial). Stacks/ref são consulta sob demanda.
build_blob() {
  cat "$AGENTS_FILE"
  for f in "$AIS_HOME"/core/*.md; do
    printf '\n\n---\n\n'; cat "$f"
  done
}

# Insere/atualiza o bloco gerenciado num arquivo markdown.
# Args: FILE  CONTENT(string)
upsert_block() {
  local file="$1" content="$2" tmp new
  new="$(printf '%s\n%s\n%s\n' "$BEGIN" "$content" "$END")"
  if [ -f "$file" ] && grep -qF "$BEGIN" "$file"; then
    # Substitui o conteúdo entre marcadores, preservando o resto.
    # 'new' é multilinha → passa via ENVIRON (awk -v não aceita newlines reais).
    tmp="$(AIS_REPL="$new" awk -v b="$BEGIN" -v e="$END" '
      index($0,b){print ENVIRON["AIS_REPL"]; skip=1; next}
      index($0,e){skip=0; next}
      !skip{print}
    ' "$file")"
  else
    tmp="$( [ -f "$file" ] && cat "$file"; printf '\n%s\n' "$new")"
  fi
  if [ -f "$file" ] && [ "$tmp" = "$(cat "$file")" ]; then
    ok "$(basename "$(dirname "$file")")/$(basename "$file") já em dia"; return 0
  fi
  case "$MODE" in
    check) chg "$file precisa de sync"; return 0 ;;
    dry)   chg "$file (dry-run): atualizaria bloco ai-standards"; return 0 ;;
    apply) printf '%s\n' "$tmp" > "$file"; chg "$file atualizado"; return 0 ;;
  esac
}

# Copia um script gerenciado para DEST (idempotente; compara CONTEÚDO com cmp).
# Só age se o diretório do agente existir. Backup rolante .ais-bak ao substituir.
# Args: SRC DEST LABEL
deploy_script() {
  local src="$1" dest="$2" label="$3" destdir
  destdir="$(dirname "$dest")"
  [ -d "$destdir" ] || { skip "$label ausente"; return 0; }
  if [ -f "$dest" ] && cmp -s "$src" "$dest"; then
    ok "$label já em dia"; return 0
  fi
  case "$MODE" in
    check) chg "$label desatualizada"; return 0 ;;
    dry)   chg "$label (dry-run): copiaria statusline → $dest"; return 0 ;;
    apply)
      [ -f "$dest" ] && cp "$dest" "$dest.ais-bak"
      cp "$src" "$dest" && chmod +x "$dest" && chg "$label atualizada"
      return 0 ;;
  esac
}

# Garante symlink dest → src (idempotente). Preferido quando o agent NÃO expande
# @import e precisa do conteúdo real do AGENTS.md (ex.: Grok).
# Args: SRC DEST LABEL
ensure_symlink() {
  local src="$1" dest="$2" label="$3" cur
  [ -e "$src" ] || { chg "$label: fonte ausente ($src)"; return 0; }
  if [ -L "$dest" ]; then
    cur="$(readlink "$dest" 2>/dev/null || true)"
    if [ "$cur" = "$src" ]; then ok "$label já em dia (symlink)"; return 0; fi
  elif [ -f "$dest" ]; then
    # arquivo regular: será substituído pelo symlink (backup .ais-bak)
    :
  elif [ -e "$dest" ]; then
    chg "$label: destino existe e não é arquivo/symlink — não toco"; return 0
  fi
  case "$MODE" in
    check) chg "$label precisa de symlink → $src"; return 0 ;;
    dry)   chg "$label (dry-run): ln -sfn $src $dest"; return 0 ;;
    apply)
      [ -f "$dest" ] && [ ! -L "$dest" ] && cp "$dest" "$dest.ais-bak"
      mkdir -p "$(dirname "$dest")"
      ln -sfn "$src" "$dest" && chg "$label → $src"
      return 0 ;;
  esac
}

# Garante .statusLine no settings.json (schema Claude/Gemini) via jq. Não clobbera
# um statusLine custom alheio: só (re)liga se ausente ou se já era statusline-command.sh.
# Args: SETTINGS_JSON COMMAND LABEL
wire_json_statusline() {
  local file="$1" cmd="$2" label="$3" cur tmp
  [ -f "$file" ] || return 0   # sem settings.json → nada a religar
  if ! command -v jq >/dev/null 2>&1; then chg "$label: jq ausente — religue statusLine manual"; return 0; fi
  if ! jq -e . "$file" >/dev/null 2>&1; then chg "$label: settings.json inválido p/ jq — religue manual"; return 0; fi
  cur="$(jq -r '.statusLine.command // empty' "$file" 2>/dev/null)"
  [ "$cur" = "$cmd" ] && { ok "$label: statusLine já religada"; return 0; }
  case "$cur" in
    ""|*statusline-command.sh*) : ;;
    *) skip "$label: statusLine custom — não toco ($cur)"; return 0 ;;
  esac
  case "$MODE" in
    check) chg "$label: religaria statusLine"; return 0 ;;
    dry)   chg "$label (dry-run): setaria .statusLine.command"; return 0 ;;
    apply)
      tmp="$(jq --arg c "$cmd" '.statusLine = {type:"command", command:$c}' "$file")" \
        && printf '%s\n' "$tmp" > "$file" && chg "$label: statusLine religada"
      return 0 ;;
  esac
}

echo "ai-standards sync  [$MODE]  fonte: $AIS_HOME"

# ── Claude Code ──────────────────────────────────────────────────────────────
if [ -d "$HOME/.claude" ]; then
  upsert_block "$HOME/.claude/CLAUDE.md" "$IMPORT_LINE"
else skip "Claude ausente"; fi

# ── Codex ────────────────────────────────────────────────────────────────────
if [ -d "$HOME/.codex" ]; then
  upsert_block "$HOME/.codex/AGENTS.md" "$IMPORT_LINE"
else skip "Codex ausente"; fi

# ── Gemini CLI ───────────────────────────────────────────────────────────────
if [ -d "$HOME/.gemini" ]; then
  upsert_block "$HOME/.gemini/GEMINI.md" "$IMPORT_LINE"
else skip "Gemini ausente"; fi

# ── Grok CLI (xAI) ───────────────────────────────────────────────────────────
# Grok carrega ~/.grok/AGENTS.md como texto integral (NÃO expande @import como
# Claude). Symlink para a fonte = mesma água, zero drift de conteúdo.
if [ -d "$HOME/.grok" ]; then
  ensure_symlink "$AGENTS_FILE" "$HOME/.grok/AGENTS.md" "grok/AGENTS.md"
else skip "Grok ausente"; fi

# ── opencode (JSON: instructions[]) ──────────────────────────────────────────
# Mantém SÓ a fonte canônica (remove paths /tmp ou clones antigos).
OPENCODE_CFG=""
for cand in "$HOME/.config/opencode/opencode.jsonc" "$HOME/.config/opencode/opencode.json"; do
  [ -f "$cand" ] && OPENCODE_CFG="$cand" && break
done
if [ -n "$OPENCODE_CFG" ]; then
  if command -v jq >/dev/null 2>&1; then
    if jq -e . "$OPENCODE_CFG" >/dev/null 2>&1; then
      cur="$(jq -c '(.instructions // [])' "$OPENCODE_CFG" 2>/dev/null)"
      want="$(jq -nc --arg p "$AGENTS_FILE" '[$p]')"
      if [ "$cur" = "$want" ]; then ok "opencode instructions já é só a fonte"
      else
        case "$MODE" in
          check|dry) chg "opencode.json: fixaria instructions[] → só $AGENTS_FILE" ;;
          apply) tmp="$(jq --arg p "$AGENTS_FILE" '.instructions = [$p]' "$OPENCODE_CFG")" \
                   && printf '%s\n' "$tmp" > "$OPENCODE_CFG" && chg "opencode instructions[] → fonte única" ;;
        esac
      fi
    else chg "opencode: $OPENCODE_CFG tem comentários (jsonc) — adicione manualmente: \"instructions\":[\"$AGENTS_FILE\"]"; fi
  else chg "jq ausente — não dá pra editar opencode.json com segurança"; fi
else skip "opencode ausente"; fi

# ── Crush (best-effort: context_paths) ───────────────────────────────────────
CRUSH_CFG="$HOME/.config/crush/crush.json"
if [ -f "$CRUSH_CFG" ] && command -v jq >/dev/null 2>&1 && jq -e . "$CRUSH_CFG" >/dev/null 2>&1; then
  cur="$(jq -c '(.options.context_paths // [])' "$CRUSH_CFG" 2>/dev/null)"
  want="$(jq -nc --arg p "$AGENTS_FILE" '[$p]')"
  if [ "$cur" = "$want" ]; then ok "Crush context_paths já é só a fonte"
  else
    case "$MODE" in
      check|dry) chg "Crush: fixaria options.context_paths → só $AGENTS_FILE" ;;
      apply) tmp="$(jq --arg p "$AGENTS_FILE" '.options = ((.options // {}) + {context_paths: [$p]})' "$CRUSH_CFG")" \
               && printf '%s\n' "$tmp" > "$CRUSH_CFG" && chg "Crush context_paths → fonte única" ;;
    esac
  fi
elif [ -d "$HOME/.crush" ] || [ -d "$HOME/.config/crush" ]; then
  skip "Crush presente mas sem crush.json editável — veja INSTALL.md (best-effort)"
else skip "Crush ausente"; fi

# ── GitHub Copilot CLI (best-effort: cópia de instruções) ────────────────────
if [ -d "$HOME/.copilot" ]; then
  COPILOT_FILE="$HOME/.copilot/copilot-instructions.md"
  upsert_block "$COPILOT_FILE" "$IMPORT_LINE"
  skip "Copilot: arquivo gerado em ~/.copilot/copilot-instructions.md (confirme se o CLI o lê — best-effort)"
else skip "Copilot ausente"; fi

# ── Cursor / cagent: manuais (ver INSTALL.md) ────────────────────────────────
[ -d "$HOME/.cursor" ] && skip "Cursor: User Rules é UI; por-projeto via .cursor/rules/ (manual). Grok compat também lê ~/.cursor se habilitado."
[ -d "$HOME/.cagent" ] && skip "cagent: baseado em store (manual)"

# ── Statusline (scripts gerenciados) ─────────────────────────────────────────
# Claude, Gemini e Antigravity compartilham o MESMO script (schema do Claude Code).
# Cursor tem schema próprio → script próprio. Distribui só onde o agente existe.
SL_PREMIUM="$AIS_HOME/statusline/statusline-command.sh"
SL_CURSOR="$AIS_HOME/statusline/statusline-cursor.sh"
if [ -f "$SL_PREMIUM" ]; then
  deploy_script "$SL_PREMIUM" "$HOME/.claude/statusline-command.sh" "claude/statusline"
  wire_json_statusline "$HOME/.claude/settings.json" "bash $HOME/.claude/statusline-command.sh" "claude/statusline"
  deploy_script "$SL_PREMIUM" "$HOME/.gemini/statusline-command.sh" "gemini/statusline"
  wire_json_statusline "$HOME/.gemini/settings.json" "bash $HOME/.gemini/statusline-command.sh" "gemini/statusline"
  deploy_script "$SL_PREMIUM" "$HOME/.gemini/antigravity-cli/statusline-command.sh" "antigravity/statusline"
  wire_json_statusline "$HOME/.gemini/antigravity-cli/settings.json" "bash $HOME/.gemini/antigravity-cli/statusline-command.sh" "antigravity/statusline"
else skip "statusline/statusline-command.sh ausente na fonte"; fi
# Cursor: wiring fica no cli-config.json (manual/UI) — aqui só o script.
[ -f "$SL_CURSOR" ] && deploy_script "$SL_CURSOR" "$HOME/.cursor/statusline.sh" "cursor/statusline"

echo
if [ "$MODE" = "check" ] && [ "$DRIFT" -ne 0 ]; then
  echo "${c_y}drift detectado — rode 'sync-agents.sh' para aplicar.${c_r}"; exit 1
fi
echo "${c_g}sync concluído.${c_r}"
