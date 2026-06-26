#!/usr/bin/env bash
# statusline-cursor.sh — status line para o Cursor CLI.
#
# MANAGED BY ai-standards — bin/sync-agents.sh copia este arquivo para
# ~/.cursor/statusline.sh. NÃO EDITE a cópia gerada; edite no repo e rode
# sync-agents.sh. O wiring fica em ~/.cursor/cli-config.json (manual/UI).
#
# Cursor usa schema PRÓPRIO (diferente do Claude): .model.param_summary,
# .model.max_mode, .autorun, .vim.mode, .worktree.name. PCT já vem floored via jq
# (locale-safe — não usa printf "%f").
input=$(cat)

MODEL=$(echo "$input" | jq -r '.model.display_name // "?"')
PARAM=$(echo "$input" | jq -r '.model.param_summary // empty')
MAX=$(echo "$input" | jq -r '.model.max_mode // false')
DIR=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // "?"')
PCT=$(echo "$input" | jq -r '(.context_window.used_percentage // 0) | if type == "number" then floor else 0 end')
SESSION=$(echo "$input" | jq -r '.session_name // empty')
WORKTREE=$(echo "$input" | jq -r '.worktree.name // empty')
VIM=$(echo "$input" | jq -r '.vim.mode // empty')
AUTORUN=$(echo "$input" | jq -r '.autorun // false')

# model label
LABEL="$MODEL"
[ -n "$PARAM" ] && LABEL="$LABEL $PARAM"
[ "$MAX" = "true" ] && LABEL="$LABEL · max"

# context bar
BAR_WIDTH=10
FILLED=$((PCT * BAR_WIDTH / 100))
EMPTY=$((BAR_WIDTH - FILLED))
BAR=""
[ "$FILLED" -gt 0 ] && printf -v FILL "%${FILLED}s" && BAR="${FILL// /▓}"
[ "$EMPTY" -gt 0 ] && printf -v PAD "%${EMPTY}s" && BAR="${BAR}${PAD// /░}"

# git branch
BRANCH=""
if git -C "$DIR" rev-parse --git-dir > /dev/null 2>&1; then
  BRANCH=$(git -C "$DIR" branch --show-current 2>/dev/null)
  [ -n "$BRANCH" ] && BRANCH=" · $BRANCH"
fi

# extras
EXTRAS=""
[ -n "$SESSION" ] && EXTRAS="$EXTRAS · $SESSION"
[ -n "$WORKTREE" ] && EXTRAS="$EXTRAS · wt:$WORKTREE"
[ -n "$VIM" ] && EXTRAS="$EXTRAS · vim:$VIM"
[ "$AUTORUN" = "true" ] && EXTRAS="$EXTRAS · autorun"

printf "\033[36m%s\033[0m\033[90m%s\033[0m" "$LABEL" "$EXTRAS"
printf "  \033[90m%s\033[0m" "${DIR##*/}$BRANCH"
printf "  ctx \033[33m%s\033[0m \033[90m%s%%\033[0m\n" "$BAR" "$PCT"
