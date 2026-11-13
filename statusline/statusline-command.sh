#!/usr/bin/env bash
# statusline-command.sh — premium AI-agent status line (context bar, tokens, cost).
#
# MANAGED BY ai-standards — bin/sync-agents.sh distribui este arquivo para cada
# agente presente. NÃO EDITE as cópias geradas (~/.claude, ~/.grok, …); edite
# statusline/statusline-command.sh no repo ai-standards e rode sync-agents.sh.
#
# Um único script para todos os harnesses com statusline por comando. O jq abaixo
# NORMALIZA os schemas conhecidos para as mesmas variáveis:
#   - Claude Code / Antigravity / Copilot CLI / Qwen Code: .model{}, .workspace.current_dir,
#     .context_window.{context_window_size,used_percentage,current_usage}, .cost.*
#     Doc: https://code.claude.com/docs/en/statusline.md
#   - Antigravity também envia .vcs{branch,dirty}: branch + sujeira vêm do payload,
#     sem fork de git. Doc: https://www.antigravity.google/docs/cli/statusline/
#   - Grok CLI: mesmo formato + .context_window.context_tokens, .workspace.branch
#   - Qwen Code: também .git.branch no payload de statusline
#   - Kimi Code: plano — .model (string), .cwd, .gitBranch, .contextUsage (0–1),
#     .contextTokens, .maxContextTokens. Kimi usa só a 1ª linha e mata em 300 ms.
#   - pi: payload montado pela extensão pi-extensions/statusline no formato Claude.
# Sem expires_at, "cache 5m" é a duração configurada. Com prompt_cache.expires_at,
# a linha mostra o tempo restante (cache 4m02) ou "cache cold". display=extension
# deixa o segmento para o processo dono (extensão pi).
#
# Largura: AI_STATUSLINE_COLUMNS (extensão pi; 0 = desconhecida), .terminal_width
# (Antigravity), COLUMNS (Claude Code) ou o tty. Se a linha não cabe, os harnesses
# que desenham várias linhas (Claude, pi, Qwen; AI_STATUSLINE_MAX_LINES=1|2 força)
# recebem "onde" (dir, branch, modelo) na 1ª e as métricas na 2ª; persistindo o
# aperto, o path vira …/pai/dir e somem os detalhes de tokens. Sem largura: 1 linha.

unset LC_ALL 2>/dev/null || true
export LC_NUMERIC=C
set -uo pipefail

# Leitura do payload com deadline: se o harness mantiver o stdin aberto sem EOF,
# um `cat` bloquearia até o harness matar o processo (signal: killed, stderr
# vazio). `read -d ''` lê tudo até EOF (retorna != 0 sem NUL — daí o `|| true`);
# `-t` garante saída limpa (exit 0) quando nada chega a tempo. Portável (sem
# `timeout`, ausente no macOS padrão).
sl_input_timeout="${AI_STATUSLINE_INPUT_TIMEOUT:-2}"
case "$sl_input_timeout" in
  ''|*[!0-9]*) sl_input_timeout=2 ;;
esac
input=""
IFS= read -r -d '' -t "$sl_input_timeout" input || true
# Vazio ou só-espaço (ex: `echo ""` não fecha como JSON): sai sem desenhar nada.
# `$(cat)` antigo descartava trailing newlines; o `read -d ''` preserva — daí o
# filtro explícito para manter o contrato do teste empty/zero.
[ -z "$input" ] && exit 0
case "$input" in
  *[![:space:]]*) ;;
  *) exit 0 ;;
esac
# Diagnóstico opt-in: grava o último payload recebido (pode conter e-mail/ids; arquivo 0600).
if [ -n "${AI_STATUSLINE_DEBUG_PAYLOAD:-}" ]; then
  ( umask 077; printf '%s\n' "$input" > "$AI_STATUSLINE_DEBUG_PAYLOAD" ) 2>/dev/null || true
fi

# Defaults: se o jq falhar (JSON inválido/jq ausente) a linha sai vazia, sem abortar no set -u.
CWD="" MODEL="" BRANCH_HINT="" VCS_DIRTY_HINT="" HARNESS_HINT="" TERM_WIDTH="" CACHE_TTL="" CACHE_EXPIRES="" CACHE_WARM="" CACHE_FLOOR=0 CACHE_DISPLAY="" CTX_SIZE=0 USED_INT=0
FMT_USED="0" FMT_TOTAL="0" FMT_REM="0" FMT_COST=""

# --- Single-pass JQ Parse & Exact Metric Calculation ---
eval "$(
  printf '%s' "$input" | jq -r '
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

    (.context_window // {}) as $cw |
    (.workspace.current_dir // .workspace.current_dir_path // .cwd // "") as $cwd |
    (if (.model | type) == "object" then (.model.display_name // .model.id)
     elif (.model | type) == "string" then .model
     else null end // "") as $model |
    (.workspace.branch // .git.branch // .gitBranch // .vcs.branch // "") as $branch |
    (if .vcs.dirty == true then "true" elif .vcs.dirty == false then "false" else "" end) as $vcs_dirty |
    (if (.harness | type) == "string" then (.harness | ascii_downcase | gsub("[^a-z0-9_-]"; "")) else "" end) as $harness |
    (if (.terminal_width | type) == "number" and .terminal_width > 0 then (.terminal_width | floor | tostring) else "" end) as $term_width |
    (.prompt_cache.ttl // .cache.ttl // .cache_ttl // .prompt_cache_ttl // .promptCacheTtl // "") as $cache_ttl |
    (if (.prompt_cache.expires_at | type) == "number" then (.prompt_cache.expires_at | floor | tostring) else "" end) as $cache_expires |
    (if .prompt_cache.warm == false then "false" elif .prompt_cache.warm == true then "true" else "" end) as $cache_warm |
    (if .prompt_cache.floor == true then "1" else "0" end) as $cache_floor |
    (if .prompt_cache.display == "extension" then "extension" else "" end) as $cache_display |
    (($cw.context_window_size // $cw.displayed_context_limit // .maxContextTokens) | n) as $ctx_size |
    (($cw.used_percentage // (if .contextUsage != null then (.contextUsage | n) * 100 else null end)) | n) as $raw_pct |
    .cost.total_cost_usd as $cost |
    $cw.current_usage as $cu |

    # In-context tokens for the current prompt, most precise source first:
    # 1. current_usage (Claude/Copilot) with actual input/cache tokens
    # 2. explicit counters (Grok context_tokens, Copilot current_context_tokens, Kimi contextTokens)
    # 3. used_percentage * context_window_size
    (
      if ($cu | type == "object") and ($cu.input_tokens != null) and ((($cu.input_tokens | n) > 0) or (($cu.cache_read_input_tokens | n) > 0)) then
        (($cu.input_tokens | n) + ($cu.cache_creation_input_tokens | n) + ($cu.cache_read_input_tokens | n))
      elif (($cw.context_tokens // $cw.current_context_tokens // .contextTokens // (if ($cw.current_usage | type) != "object" then $cw.current_usage else null end)) | n) > 0 then
        (($cw.context_tokens // $cw.current_context_tokens // .contextTokens // (if ($cw.current_usage | type) != "object" then $cw.current_usage else null end)) | n)
      elif $ctx_size > 0 and $raw_pct > 0 then
        (($ctx_size * $raw_pct / 100) | round)
      else
        0
      end
    ) as $in_ctx_tokens |

    (
      if $raw_pct > 0 then $raw_pct
      elif $ctx_size > 0 and $in_ctx_tokens > 0 then (($in_ctx_tokens / $ctx_size * 1000) | round / 10)
      else 0
      end
    ) as $used_pct |

    ([0, ([100, ($used_pct | round)] | min)] | max) as $used_int |
    (if $ctx_size > 0 then ([0, ($ctx_size - $in_ctx_tokens)] | max) else 0 end) as $rem_tokens |

    [
      "CWD=\($cwd | @sh)",
      "MODEL=\($model | tostring | @sh)",
      "BRANCH_HINT=\($branch | tostring | @sh)",
      "VCS_DIRTY_HINT=\($vcs_dirty | @sh)",
      "HARNESS_HINT=\($harness | @sh)",
      "TERM_WIDTH=\($term_width | @sh)",
      "CACHE_TTL=\($cache_ttl | tostring | @sh)",
      "CACHE_EXPIRES=\($cache_expires | @sh)",
      "CACHE_WARM=\($cache_warm | @sh)",
      "CACHE_FLOOR=\($cache_floor)",
      "CACHE_DISPLAY=\($cache_display | @sh)",
      "CTX_SIZE=\($ctx_size | floor)",
      "USED_INT=\($used_int)",
      "FMT_USED=\($in_ctx_tokens | fmt_tok | @sh)",
      "FMT_TOTAL=\($ctx_size | fmt_tok | @sh)",
      "FMT_REM=\($rem_tokens | fmt_tok | @sh)",
      "FMT_COST=\($cost | fmt_cost | @sh)"
    ] | join("\n")
  ' 2>/dev/null
)"

# An explicit local override wins over optional fields in harness payloads.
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
[ -n "$CWD" ] || CWD="$(pwd)"
# Windows (Git Bash): o payload traz C:\Users\...; sem converter, o printf '%b' lê as
# barras como escapes (\a, \U) e o "~" nunca casa com $HOME (/c/Users/...).
if [[ "$CWD" == [A-Za-z]:[\\/]* ]] && command -v cygpath >/dev/null 2>&1; then
  CWD="$(cygpath -u "$CWD")"
fi
case "$CWD" in
  "$home")    dir_path="~" ;;
  "$home"/*)  dir_path="~${CWD#"$home"}" ;;
  *)          dir_path="$CWD" ;;
esac
# Forma curta para linhas apertadas: só os dois últimos níveis (…/pai/dir).
dir_short="$dir_path"
# `(~|)` (empty alternative) is rejected by the macOS regcomp; `~?` is portable.
short_re='^~?/([^/]+/)+([^/]+/[^/]+)$'
if [[ "$dir_path" =~ $short_re ]] && [[ "$dir_path" == */*/*/* ]]; then
  dir_short="…/${BASH_REMATCH[2]}"
fi

# --- Git Branch ---
# Uma única chamada (porcelain v2 traz branch + sujeira) e --no-optional-locks:
# a statusline roda o tempo todo e não pode disputar o index.lock com o git do agente.
# Quando o payload já traz branch + dirty explícitos (Antigravity `vcs`), o fork
# do git é pulado — além de mais rápido, evita uma fonte de timeout/kill.
git_info=""
branch="" dirty="" oid=""
if [ -n "$VCS_DIRTY_HINT" ]; then
  branch="$BRANCH_HINT"
  [ "$VCS_DIRTY_HINT" = "true" ] && dirty="*"
elif [ -d "$CWD" ] && git_out=$(git --no-optional-locks -C "$CWD" status --porcelain=v2 --branch 2>/dev/null); then
  while IFS= read -r line; do
    case "$line" in
      "# branch.head "*) branch="${line#"# branch.head "}" ;;
      "# branch.oid "*)  oid="${line#"# branch.oid "}" ;;
      "#"*) ;;
      ?*) dirty="*"; break ;;
    esac
  done <<< "$git_out"
  [ "$branch" = "(detached)" ] && branch="${oid:0:7}"
fi
[ -z "$branch" ] && branch="$BRANCH_HINT"
[ -n "$branch" ] && git_info=" ${c_git}${branch}${dirty}${c_reset}"

# --- Model ---
model_info=""
if [ -n "$MODEL" ]; then
  model_compact=$(printf '%s' "$MODEL" | sed -E 's/^(Claude|Gemini) //')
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
    caveman_info=" ${c_caveman}🗿 ${caveman_badge}${c_reset}"
  fi
fi

# --- Context Window & Tokens ---
ctx_info="" ctx_core=""
if [ "$CTX_SIZE" -gt 0 ] || [ "$USED_INT" -gt 0 ]; then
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

  ctx_core=" ${bar_color}📊 [${bar}] ${USED_INT}%${c_reset}"
  ctx_info="${ctx_core}${token_metrics}"
fi

# --- Cost ---
cost_info=""
if [ -n "$FMT_COST" ]; then
  cost_info=" ${c_cost}💵 ${FMT_COST}${c_reset}"
fi

# --- Prompt cache: countdown when expires_at is known, else configured duration ---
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

cache_info=""
if [ "$CACHE_DISPLAY" = "extension" ]; then
  cache_info=""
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
  cache_info=" ${c_dim}${cache_text}${c_reset}"
elif [[ "$CACHE_TTL" =~ ^[0-9]+[smhd]$ ]]; then
  cache_info=" ${c_dim}cache ${CACHE_TTL}${c_reset}"
fi

# --- Usage segment (cota/saldo do provider ativo, via ai-usage; só lê cache) ---
# Harness: .harness do payload; sem ele, pelo diretório de instalação do script.
harness="$HARNESS_HINT"
if [ -z "$harness" ]; then
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ] && [ "$script_dir" = "${CLAUDE_CONFIG_DIR%/}" ]; then harness=claude; fi
  case "$script_dir" in
    */.claude)                 harness=claude ;;
    */.gemini/antigravity-cli) harness=antigravity ;;
    */.copilot)                harness=copilot ;;
    */.grok)                   harness=grok ;;
    */.kimi-code)              harness=kimi ;;
    */.pi/agent)               harness=pi ;;
    */.qwen)                   harness=qwen ;;
  esac
fi
usage_seg=""
AI_USAGE="${AI_STANDARDS_HOME:-$HOME/.config/ai-standards}/statusline/usage/ai-usage"
# off esconde tudo, inclusive a cota nativa do payload (que o ai-usage mostraria mesmo sem provider).
if [ -x "$AI_USAGE" ] && [ "${AI_STATUSLINE_USAGE_PROVIDER:-}" != off ]; then
  usage_info=$(printf '%s' "$input" | AI_USAGE_HARNESS="$harness" "$AI_USAGE" segment --harness "$harness" 2>/dev/null) || usage_info=""
  if [ -n "$usage_info" ]; then usage_seg=" ${usage_info}"; fi
fi

# --- Layout (segmentos vazios não deixam "|" sobrando) ---
sep="  ${c_dim}|${c_reset}"

# Onde: dir + branch | modelo + caveman.
where_line() {
  local l=" ${c_dir}$1${c_reset}${git_info}"
  [ -n "${model_info}${caveman_info}" ] && l="${l}${sep}${model_info}${caveman_info}"
  printf '%s' "$l"
}
# Junta dois grupos com o separador, sem "|" sobrando quando um está vazio.
join_groups() {
  if [ -n "$2" ]; then printf '%s%s%s' "$1" "$sep" "$2"; else printf '%s' "$1"; fi
}
# Colunas visíveis: sem ANSI; emoji ocupam 2 colunas.
vis_len() {
  local s wide
  s=$(printf '%b' "$1" | sed $'s/\x1b\\[[0-9;]*m//g')
  wide="${s//[^🤖💵🗿📊⏳💰🏷]/}"
  printf '%d' $(( ${#s} + ${#wide} ))
}
# Verdadeiro quando todas as linhas (separadas por \n literal) cabem em $sl_cols.
fits() {
  local rest="$1" part
  while :; do
    part="${rest%%\\n*}"
    [ "$(vis_len "$part")" -le "$sl_cols" ] || return 1
    [ "$part" = "$rest" ] && return 0
    rest="${rest#*\\n}"
  done
}

metrics="${ctx_info}${cost_info}${cache_info}${usage_seg}"
metrics_short="${ctx_core}${cost_info}${cache_info}${usage_seg}"
full=$(join_groups "$(where_line "$dir_path")" "$metrics")

if [ -n "${AI_STATUSLINE_COLUMNS+set}" ]; then
  sl_cols="$AI_STATUSLINE_COLUMNS"
elif [ -n "$TERM_WIDTH" ]; then
  sl_cols="$TERM_WIDTH"
elif [ -n "${COLUMNS:-}" ]; then
  sl_cols="$COLUMNS"
else
  sl_cols=$( { stty size </dev/tty; } 2>/dev/null | awk '{print $2}')
fi
[[ "${sl_cols:-}" =~ ^[0-9]+$ ]] || sl_cols=0

case "${AI_STATUSLINE_MAX_LINES:-}" in
  1|2) max_lines="$AI_STATUSLINE_MAX_LINES" ;;
  *) case "$harness" in claude|pi|qwen) max_lines=2 ;; *) max_lines=1 ;; esac ;;
esac

# Candidatos do mais rico ao mais enxuto; vale o primeiro que cabe, senão o último.
candidates=("$full")
if [ "$max_lines" -ge 2 ] && [ -n "$metrics" ]; then
  candidates+=("$(where_line "$dir_path")\\n${metrics}")
  candidates+=("$(where_line "$dir_short")\\n${metrics_short}")
  # Path + branch longos: só eles na 1ª linha, modelo vai para a das métricas.
  candidates+=(" ${c_dir}${dir_short}${c_reset}${git_info}\\n$(join_groups "${model_info}${caveman_info}" "$metrics_short")")
else
  candidates+=("$(join_groups "$(where_line "$dir_short")" "$metrics_short")")
fi
out="$full"
if [ "$sl_cols" -gt 0 ]; then
  for out in "${candidates[@]}"; do
    fits "$out" && break
  done
fi
printf '%b\n' "$out"
