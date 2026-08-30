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

unset LC_ALL 2>/dev/null || true
export LC_NUMERIC=C
set -uo pipefail

input=$(cat)
[ -z "$input" ] && exit 0

# --- Single-pass JQ Parse & Exact Metric Calculation ---
eval "$(
  echo "$input" | jq -r '
    def s: if . == null or . == "" then "" else . end;
    def n: if . == null or . == "" then 0 else (. | tonumber? // 0) end;

    def fmt_tok:
      if . == null or . <= 0 then "0"
      elif . >= 10000000 then "\((. / 1000000 | round))M"
      elif . >= 1000000 then "\((. / 100000 | round / 10))M" | sub("\\.0M$"; "M")
      elif . >= 10000 then "\((. / 1000 | round))k"
      elif . >= 1000 then "\((. / 100 | round / 10))k" | sub("\\.0k$"; "k")
      else tostring end;

    def fmt_cost:
      if . == null or . == "" then ""
      else
        (tonumber? // 0) as $c |
        if $c <= 0 then ""
        elif $c < 0.01 then ("$" + (($c * 1000 | round / 1000) | tostring))
        else ("$" + (
          ($c * 100 | round / 100) | tostring |
          if test("\\.") then
            if test("\\.[0-9]$") then . + "0" else . end
          else . + ".00" end
        ))
        end
      end;

    (.workspace.current_dir // .cwd // "") as $cwd |
    (.model.display_name // .model.id // "") as $model |
    ((.context_window.context_window_size // 0) | n) as $ctx_size |
    ((.context_window.used_percentage // 0) | n) as $raw_pct |
    ((.context_window.total_input_tokens // 0) | n) as $total_in |
    ((.context_window.total_output_tokens // 0) | n) as $total_out |
    .cost.total_cost_usd as $cost |
    .context_window.current_usage as $cu |

    # In-context tokens for the current prompt:
    # 1. From current_usage if populated with actual input/cache tokens
    # 2. Or computed from used_percentage * context_window_size
    (
      if ($cu | type == "object") and ($cu.input_tokens != null) and ((($cu.input_tokens | n) > 0) or (($cu.cache_read_input_tokens | n) > 0)) then
        (($cu.input_tokens | n) + ($cu.cache_creation_input_tokens | n) + ($cu.cache_read_input_tokens | n))
      elif $ctx_size > 0 and $raw_pct > 0 then
        (($ctx_size * $raw_pct / 100) | round)
      else
        0
      end
    ) as $in_ctx_tokens |

    # True context window percentage:
    (
      if $raw_pct > 0 then
        $raw_pct
      elif $ctx_size > 0 and $in_ctx_tokens > 0 then
        (($in_ctx_tokens / $ctx_size * 1000) | round / 10)
      else
        0
      end
    ) as $used_pct |

    (
      if $used_pct > 100 then 100
      elif $used_pct < 0 then 0
      else ($used_pct | round)
      end
    ) as $used_int |

    # Remaining context tokens:
    (
      if $ctx_size > 0 then
        ([0, ($ctx_size - $in_ctx_tokens)] | max)
      else
        0
      end
    ) as $rem_tokens |

    ($total_in + $total_out) as $sess_tokens |

    [
      "CWD=\($cwd | @sh)",
      "MODEL=\($model | @sh)",
      "CTX_SIZE=\($ctx_size)",
      "USED_PCT=\($used_pct)",
      "USED_INT=\($used_int)",
      "IN_CTX_TOKENS=\($in_ctx_tokens)",
      "REM_TOKENS=\($rem_tokens)",
      "SESS_TOKENS=\($sess_tokens)",
      "FMT_USED=\($in_ctx_tokens | fmt_tok | @sh)",
      "FMT_TOTAL=\($ctx_size | fmt_tok | @sh)",
      "FMT_REM=\($rem_tokens | fmt_tok | @sh)",
      "FMT_SESS=\($sess_tokens | fmt_tok | @sh)",
      "FMT_COST=\($cost | fmt_cost | @sh)"
    ] | join("\n")
  '
)"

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
c_caveman="\033[38;5;172m"  # Caveman Amber

# --- CWD (Directory) ---
home="$HOME"
if [ -n "$CWD" ]; then
  case "$CWD" in
    "$home")    dir_path="~" ;;
    "$home"/*)  dir_path="~${CWD#$home}" ;;
    *)          dir_path="$CWD" ;;
  esac
else
  dir_path="$(pwd | sed "s|^$HOME|~|")"
fi
dir_info=" ${c_dir}${dir_path}${c_reset}"

# --- Git Branch ---
git_info=""
if [ -n "$CWD" ] && git -C "$CWD" rev-parse --git-dir > /dev/null 2>&1; then
  branch=$(git -C "$CWD" branch --show-current 2>/dev/null || git -C "$CWD" rev-parse --short HEAD 2>/dev/null || true)
  if [ -n "$branch" ]; then
    dirty=""
    if [ -n "$(git -C "$CWD" status --porcelain 2>/dev/null)" ]; then
      dirty="*"
    fi
    git_info=" ${c_git}${branch}${dirty}${c_reset}"
  fi
fi

# --- Model ---
model_info=""
if [ -n "$MODEL" ]; then
  model_compact=$(echo "$MODEL" | sed -E 's/^(Claude|Gemini) //')
  model_info=" ${c_model}🤖 ${model_compact}${c_reset}"
fi

# --- Caveman Badge (if active in the current harness directory) ---
caveman_info=""
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
caveman_flag="$script_dir/.caveman-active"
if [ ! -f "$caveman_flag" ] && [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
  caveman_flag="$CLAUDE_CONFIG_DIR/.caveman-active"
fi
if [ -f "$caveman_flag" ] && [ ! -L "$caveman_flag" ]; then
  cmode=$(head -c 64 "$caveman_flag" 2>/dev/null | tr -d '\n\r' | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-')
  case "$cmode" in
    off|"") ;;
    full)
      caveman_badge="[CAVEMAN]"
      ;;
    *)
      c_suffix=$(printf '%s' "$cmode" | tr '[:lower:]' '[:upper:]')
      caveman_badge="[CAVEMAN:${c_suffix}]"
      ;;
  esac
  if [ -n "${caveman_badge:-}" ]; then
    savings_file="$script_dir/.caveman-statusline-suffix"
    [ ! -f "$savings_file" ] && [ -n "${CLAUDE_CONFIG_DIR:-}" ] && savings_file="$CLAUDE_CONFIG_DIR/.caveman-statusline-suffix"
    if [ -f "$savings_file" ] && [ ! -L "$savings_file" ]; then
      savings=$(head -c 64 "$savings_file" 2>/dev/null | tr -d '\000-\037')
      [ -n "$savings" ] && caveman_badge="${caveman_badge} ${savings}"
    fi
    caveman_info=" ${c_caveman}🪨 ${caveman_badge}${c_reset}"
  fi
fi

# --- Context Window & Tokens ---
ctx_info=""
if [ "$CTX_SIZE" -gt 0 ] || [ "$USED_INT" -gt 0 ]; then
  # Dynamic bar color
  if [ "$USED_INT" -ge 80 ]; then
    bar_color="$c_red"
  elif [ "$USED_INT" -ge 50 ]; then
    bar_color="$c_yellow"
  else
    bar_color="$c_green"
  fi

  # Progress bar (10 segments)
  bar_filled=$((USED_INT / 10))
  bar_empty=$((10 - bar_filled))

  bar=""
  for ((i=0; i<bar_filled; i++)); do bar="${bar}█"; done
  for ((i=0; i<bar_empty; i++)); do bar="${bar}░"; done

  token_metrics=""
  if [ "$CTX_SIZE" -gt 0 ]; then
    token_metrics=" ${c_dim}(${FMT_USED}/${FMT_TOTAL}, ${FMT_REM} left)${c_reset}"
  fi

  ctx_info=" ${bar_color}󰘚 [${bar}] ${USED_INT}%${c_reset}${token_metrics}"
fi

# --- Cost ---
cost_info=""
if [ -n "$FMT_COST" ]; then
  cost_info=" ${c_cost}💵 ${FMT_COST}${c_reset}"
fi

# --- Print the complete status line ---
echo -e "${dir_info}${git_info}  ${c_dim}|${c_reset}${model_info}${caveman_info}  ${c_dim}|${c_reset}${ctx_info}${cost_info}"

