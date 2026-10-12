#!/usr/bin/env bash
# statusline-cursor.sh — status line para o Cursor CLI.
#
# MANAGED BY ai-standards — bin/sync-agents.sh copia este arquivo para
# ~/.cursor/statusline.sh. NÃO EDITE a cópia gerada; edite no repo e rode
# sync-agents.sh. O wiring fica em ~/.cursor/cli-config.json (manual/UI).
#
# Cursor usa schema PRÓPRIO: .model.param_summary, .model.max_mode, .autorun,
# .vim.mode, .worktree.name, .context_window.*.
set -euo pipefail
unset LC_ALL 2>/dev/null || true
export LC_NUMERIC=C

input=$(cat)
[ -z "$input" ] && exit 0
# Diagnóstico opt-in: grava o último payload recebido (pode conter e-mail/ids; arquivo 0600).
if [ -n "${AI_STATUSLINE_DEBUG_PAYLOAD:-}" ]; then
  ( umask 077; printf '%s\n' "$input" > "$AI_STATUSLINE_DEBUG_PAYLOAD" ) 2>/dev/null || true
fi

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

    (.model.display_name // "?" | @sh) as $model |
    (.model.param_summary // "" | s | @sh) as $param |
    (.model.max_mode // false | @sh) as $max |
    (.workspace.current_dir // .cwd // "?" | @sh) as $dir |
    (.prompt_cache.ttl // .cache.ttl // .cache_ttl // .prompt_cache_ttl // .promptCacheTtl // "" | @sh) as $cache_ttl |
    (if (.prompt_cache.expires_at | type) == "number" then (.prompt_cache.expires_at | floor | tostring) else "" end | @sh) as $cache_expires |
    (if .prompt_cache.warm == false then "false" elif .prompt_cache.warm == true then "true" else "" end | @sh) as $cache_warm |
    (if .prompt_cache.floor == true then "1" else "0" end) as $cache_floor |
    (if .prompt_cache.display == "extension" then "extension" else "" end | @sh) as $cache_display |
    ((.context_window.context_window_size // 0) | n) as $ctx_size |
    ((.context_window.used_percentage // 0) | n) as $raw_pct |
    .cost.total_cost_usd as $cost |
    .context_window.current_usage as $cu |

    (
      if ($cu | type == "object") and ($cu.input_tokens != null) and ((($cu.input_tokens | n) > 0) or (($cu.cache_read_input_tokens | n) > 0)) then
        (($cu.input_tokens | n) + ($cu.cache_creation_input_tokens | n) + ($cu.cache_read_input_tokens | n))
      elif $ctx_size > 0 and $raw_pct > 0 then
        (($ctx_size * $raw_pct / 100) | round)
      else
        0
      end
    ) as $in_ctx_tokens |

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
    ) as $pct_int |

    (
      if $ctx_size > 0 then
        ([0, ($ctx_size - $in_ctx_tokens)] | max)
      else
        0
      end
    ) as $rem_tokens |

    [
      "MODEL=\($model)",
      "PARAM=\($param)",
      "MAX=\($max)",
      "DIR=\($dir)",
      "CACHE_TTL=\($cache_ttl)",
      "CACHE_EXPIRES=\($cache_expires)",
      "CACHE_WARM=\($cache_warm)",
      "CACHE_FLOOR=\($cache_floor)",
      "CACHE_DISPLAY=\($cache_display)",
      "CTX_SIZE=\($ctx_size)",
      "PCT=\($used_pct)",
      "PCT_INT=\($pct_int)",
      "IN_CTX_TOKENS=\($in_ctx_tokens)",
      "REM_TOKENS=\($rem_tokens)",
      "FMT_USED=\($in_ctx_tokens | fmt_tok | @sh)",
      "FMT_TOTAL=\($ctx_size | fmt_tok | @sh)",
      "FMT_REM=\($rem_tokens | fmt_tok | @sh)",
      "FMT_COST=\($cost | fmt_cost | @sh)",
      "SESSION=\(.session_name // "" | s | @sh)",
      "WORKTREE=\(.worktree.name // "" | s | @sh)",
      "VIM=\(.vim.mode // "" | s | @sh)",
      "AUTORUN=\(.autorun // false | @sh)"
    ] | join("\n")
  '
)"

CACHE_TTL="${AI_STATUSLINE_CACHE_TTL:-$CACHE_TTL}"
if [ -z "$CACHE_TTL" ]; then
  if [ "${FORCE_PROMPT_CACHING_5M:-}" = "1" ]; then
    CACHE_TTL="5m"
  elif [ "${CLAUDE_CODE_PROMPT_CACHE_TTL:-}" = "5m" ] || [ "${CLAUDE_CODE_PROMPT_CACHE_TTL:-}" = "1h" ]; then
    CACHE_TTL="$CLAUDE_CODE_PROMPT_CACHE_TTL"
  elif [ "${ENABLE_PROMPT_CACHING_1H:-}" = "1" ]; then
    CACHE_TTL="1h"
  fi
fi

LABEL="$MODEL"
[ -n "$PARAM" ] && LABEL="$LABEL $PARAM"
[ "$MAX" = "true" ] && LABEL="$LABEL · max"

BAR_WIDTH=10
FILLED=$((PCT_INT * BAR_WIDTH / 100))
EMPTY=$((BAR_WIDTH - FILLED))
BAR=""
[ "$FILLED" -gt 0 ] && printf -v FILL "%${FILLED}s" && BAR="${FILL// /█}"
[ "$EMPTY" -gt 0 ] && printf -v PAD "%${EMPTY}s" && BAR="${BAR}${PAD// /░}"

if [ "$PCT_INT" -ge 80 ]; then
  BAR_COLOR=$'\033[38;5;203m'  # Red
elif [ "$PCT_INT" -ge 50 ]; then
  BAR_COLOR=$'\033[38;5;215m'  # Amber
else
  BAR_COLOR=$'\033[38;5;121m'  # Green
fi

BRANCH=""
DIRTY=""
if [ -n "$DIR" ] && [ "$DIR" != "?" ] && git -C "$DIR" rev-parse --git-dir > /dev/null 2>&1; then
  BRANCH=$(git -C "$DIR" branch --show-current 2>/dev/null || true)
  [ -z "$BRANCH" ] && BRANCH=$(git -C "$DIR" rev-parse --short HEAD 2>/dev/null || true)
  [ -n "$BRANCH" ] && BRANCH=" · $BRANCH"
  if [ -n "$(git -C "$DIR" status --porcelain 2>/dev/null)" ]; then
    DIRTY="*"
  fi
fi

EXTRAS=""
[ -n "$SESSION" ] && EXTRAS="$EXTRAS · $SESSION"
[ -n "$WORKTREE" ] && EXTRAS="$EXTRAS · wt:$WORKTREE"
[ -n "$VIM" ] && EXTRAS="$EXTRAS · vim:$VIM"
[ "$AUTORUN" = "true" ] && EXTRAS="$EXTRAS · autorun"

TOKEN_METRICS=""
if [ "$CTX_SIZE" -gt 0 ]; then
  TOKEN_METRICS=" \033[38;5;244m(${FMT_USED}/${FMT_TOTAL}, ${FMT_REM} left)\033[0m"
fi

COST_INFO=""
if [ -n "$FMT_COST" ]; then
  COST_INFO="  \033[38;5;114m💵 ${FMT_COST}\033[0m"
fi

cache_span() {
  local s="$1"
  if [ "$s" -ge 3600 ]; then
    printf '%dh%02d' $((s / 3600)) $(((s % 3600) / 60))
  elif [ "$s" -ge 60 ]; then
    printf '%dm%02d' $((s / 60)) $((s % 60))
  else
    printf '%ds' "$s"
  fi
}

CACHE_INFO=""
CACHE_EXPIRES="${CACHE_EXPIRES:-}"
CACHE_WARM="${CACHE_WARM:-}"
CACHE_FLOOR="${CACHE_FLOOR:-0}"
CACHE_DISPLAY="${CACHE_DISPLAY:-}"
if [ "$CACHE_DISPLAY" = "extension" ]; then
  CACHE_INFO=""
elif [[ "$CACHE_EXPIRES" =~ ^[0-9]+$ ]]; then
  cache_now="${AI_STATUSLINE_NOW:-$(date +%s)}"
  cache_rem=$((CACHE_EXPIRES - cache_now))
  if [ "$CACHE_FLOOR" = "1" ]; then
    if [ "$cache_rem" -le 0 ]; then
      cache_text="cache ?"
    else
      cache_text="cache ≥$(cache_span "$cache_rem")"
    fi
  elif [ "$CACHE_WARM" = "false" ] || [ "$cache_rem" -le 0 ]; then
    cache_text="cache cold"
  else
    cache_text="cache $(cache_span "$cache_rem")"
  fi
  CACHE_INFO="  \033[38;5;244m${cache_text}\033[0m"
elif [[ "$CACHE_TTL" =~ ^[0-9]+[smhd]$ ]]; then
  CACHE_INFO="  \033[38;5;244mcache ${CACHE_TTL}\033[0m"
fi

# Cota/saldo via ai-usage (só lê cache); harness fixo = cursor. off esconde tudo.
USAGE_INFO=""
AI_USAGE="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}/statusline/usage/ai-usage"
if [ -x "$AI_USAGE" ] && [ "${AI_STATUSLINE_USAGE_PROVIDER:-}" != off ]; then
  USAGE_INFO=$(printf '%s' "$input" | AI_USAGE_HARNESS=cursor "$AI_USAGE" segment --harness cursor 2>/dev/null) || USAGE_INFO=""
  if [ -n "$USAGE_INFO" ]; then USAGE_INFO="  ${USAGE_INFO}"; fi
fi

DIR_NAME="${DIR##*/}"
printf "\033[38;5;86m%s\033[0m\033[38;5;244m%s\033[0m" "$LABEL" "$EXTRAS"
printf "  \033[38;5;75m%s%s\033[0m" "$DIR_NAME$BRANCH" "$DIRTY"
printf "  \033[38;5;244m|\033[0m %s📊 [%s] %s%%\033[0m%b%b%b%s\n" "$BAR_COLOR" "$BAR" "$PCT_INT" "$TOKEN_METRICS" "$COST_INFO" "$CACHE_INFO" "$USAGE_INFO"
