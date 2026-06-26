#!/usr/bin/env bash
# statusline-command.sh — premium AI-agent status line (context bar, tokens, cost).
#
# MANAGED BY ai-standards — bin/sync-agents.sh distribui este arquivo para cada
# agente presente. NÃO EDITE as cópias geradas (~/.claude, ~/.gemini, …); edite
# statusline/statusline-command.sh no repo ai-standards e rode sync-agents.sh.
#
# Consome o schema JSON da statusLine do Claude Code (também usado por Gemini CLI
# e Antigravity CLI): .model, .workspace.current_dir, .context_window.*, .cost.*.
# Doc: https://code.claude.com/docs/en/statusline.md

# Força locale numérico C para que printf/awk interpretem os números de ponto
# decimal do JSON corretamente (pt_BR.UTF-8 espera vírgula e quebraria %.Nf).
# Só LC_NUMERIC é forçado — LC_CTYPE fica como está, p/ não afetar glyphs UTF-8.
export LC_NUMERIC=C

input=$(cat)

# --- Parse JSON values with jq ---
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
model=$(echo "$input" | jq -r '.model.display_name // .model.id // empty')
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
ctx_size=$(echo "$input" | jq -r '.context_window.context_window_size // 0')
input_tokens=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
output_tokens=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
cost=$(echo "$input" | jq -r '.cost.total_cost_usd // empty')

# --- Formatting functions ---
format_tokens() {
  local num=$1
  if [ -z "$num" ] || [ "$num" -le 0 ]; then
    echo "0"
    return
  fi
  awk -v n="$num" 'BEGIN {
    if (n >= 1000000) {
      printf "%.1fM", n / 1000000
    } else if (n >= 1000) {
      printf "%.1fk", n / 1000
    } else {
      print n
    }
  }' | sed 's/\.0M$/M/; s/\.0k$/k/'
}

# --- Colors ---
c_reset="\033[0m"
c_dir="\033[38;5;75m"       # Soft Blue
c_git="\033[38;5;141m"      # Soft Purple
c_model="\033[38;5;86m"     # Teal/Cyan
c_cost="\033[38;5;114m"     # Mint Green
c_dim="\033[38;5;244m"      # Grey
c_yellow="\033[38;5;215m"   # Amber/Orange
c_red="\033[38;5;203m"      # Coral/Red
c_green="\033[38;5;121m"    # Soft Green

# --- CWD (Directory) ---
home="$HOME"
if [ -n "$cwd" ]; then
  case "$cwd" in
    "$home")    dir_path="~" ;;
    "$home"/*)  dir_path="~${cwd#$home}" ;;
    *)          dir_path="$cwd" ;;
  esac
else
  dir_path="$(pwd | sed "s|^$HOME|~|")"
fi
dir_info=" ${c_dir} ${dir_path}${c_reset}"

# --- Git Branch ---
git_info=""
if [ -n "$cwd" ] && git -C "$cwd" rev-parse --git-dir > /dev/null 2>&1; then
  branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null \
           || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    git_info=" ${c_git} ${branch}${c_reset}"
  fi
fi

# --- Model ---
model_info=""
if [ -n "$model" ]; then
  # Make the model name a bit more compact if needed
  model_compact=$(echo "$model" | sed 's/Claude 3.5 /3.5 /; s/Gemini 3.5 /3.5 /')
  model_info=" ${c_model}🤖 ${model_compact}${c_reset}"
fi

# --- Cost ---
cost_info=""
if [ -n "$cost" ] && (( $(echo "$cost > 0" | bc -l 2>/dev/null || awk -v c="$cost" 'BEGIN {print (c > 0)}') )); then
  cost_formatted=$(printf "$%.2f" "$cost")
  cost_info=" ${c_cost}💵 ${cost_formatted}${c_reset}"
fi

# --- Context Window & Tokens ---
ctx_info=""
if [ -n "$used_pct" ] && [ "$used_pct" != "null" ]; then
  # Parse integers for calculation and bar display
  used_int=$(printf "%.0f" "$used_pct" 2>/dev/null || echo "0")
  if [ "$used_int" -gt 100 ]; then used_int=100; fi
  if [ "$used_int" -lt 0 ]; then used_int=0; fi

  # Calculate token amounts if context size is available
  if [ "$ctx_size" -gt 0 ]; then
    used_tokens=$((input_tokens + output_tokens))
    if [ "$used_tokens" -eq 0 ] && [ -n "$used_pct" ]; then
      # Estimate from percentage if token counts are 0
      used_tokens=$(awk -v size="$ctx_size" -v pct="$used_pct" 'BEGIN { printf "%.0f", size * pct / 100 }')
    fi
    remaining_tokens=$((ctx_size - used_tokens))
    if [ "$remaining_tokens" -lt 0 ]; then remaining_tokens=0; fi

    formatted_used=$(format_tokens "$used_tokens")
    formatted_total=$(format_tokens "$ctx_size")
    formatted_rem=$(format_tokens "$remaining_tokens")

    token_metrics="${c_dim}(${formatted_used}/${formatted_total}, ${formatted_rem} left)${c_reset}"
  else
    token_metrics=""
  fi

  # Dynamic color for the context bar
  if [ "$used_int" -ge 80 ]; then
    bar_color="$c_red"
  elif [ "$used_int" -ge 50 ]; then
    bar_color="$c_yellow"
  else
    bar_color="$c_green"
  fi

  # Build progress bar (10 segments)
  bar_filled=$((used_int / 10))
  bar_empty=$((10 - bar_filled))

  bar=""
  for ((i=0; i<bar_filled; i++)); do bar="${bar}█"; done
  for ((i=0; i<bar_empty; i++)); do bar="${bar}░"; done

  ctx_info=" ${bar_color}󰘚 [${bar}] ${used_int}%${c_reset} ${token_metrics}"
fi

# --- Print the complete status line ---
# Add clean separators and print
echo -e "${dir_info}${git_info}  ${c_dim}|${c_reset}${model_info}  ${c_dim}|${c_reset}${ctx_info}${cost_info}"
