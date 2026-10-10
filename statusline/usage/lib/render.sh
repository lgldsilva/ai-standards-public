#!/usr/bin/env bash
# render.sh — cache schema v1 → segmento de statusline, num único jq que também decide o frescor.
#   ⏳ 5h 77% ↻2h13 · sem 59%   💰 $12.34   (cor pelo menor restante)
# Janelas com resets_at no passado são descartadas; cache ok:false com dado
# antigo ganha o marcador "~"; dado preservado mais velho que AI_USAGE_MAX_STALE
# (padrão 3600 s, medido por data_at) não é mostrado. Texto vindo de API/payload é
# sanitizado (sem controles/ESC; rótulo ≤ 8; moeda só ^[A-Z]{3}$).

# shellcheck disable=SC2034  # globais USAGE_* consumidas por usage_print
# usage_eval [--stale] < json
# Define: USAGE_STALE (0/1; 1 se cache ausente/inválido/vencido), USAGE_MINPCT, USAGE_WTXT, USAGE_BTXT, USAGE_FLAG.
# shellcheck disable=SC2016  # filtro jq
USAGE_EVAL_JQ='
    def safe($n): tostring | explode | map(select(. >= 32 and . != 127 and (. < 128 or . > 159))) | .[0:$n] | implode;
    def pad2: tostring | if length < 2 then "0" + . else . end;
    def money: (if . < 0 then "-" else "" end) as $sg | ((if . < 0 then -. else . end) * 100 | round) as $c | "\($sg)\($c / 100 | floor).\($c % 100 | pad2)";
    def reset_txt:
      if . == null or . <= $now then ""
      else (. - $now) as $s
        | if $s < 3600 then " ↻\($s / 60 | floor)m"
          elif $s < 86400 then " ↻\($s / 3600 | floor)h\(($s % 3600) / 60 | floor | pad2)"
          else " ↻\($s / 86400 | floor)d" end
      end;
    . as $c
    | (if ($c | type) == "object" then $c else {} end) as $c
    | (($c.fetched_at // 0) | floor) as $fa
    | (($c.data_at // $c.fetched_at // 0) | floor) as $da
    | (($c.windows // []) | if type == "array" then . else [] end) as $allw
    | (if ($now - $da) > $maxstale and ($c.ok == false) then [] else $allw end
       | map(select(type == "object" and (.resets_at == null or .resets_at > $now)))) as $w
    | (if ($now - $da) > $maxstale and ($c.ok == false) then null else $c.balance end) as $b
    | (if $c.ok != true then $te
       else ([ (if ($allw | length) > 0 then $tw else empty end),
               (if $c.balance != null then $tb else empty end) ] | min // $tb) end) as $ttl
    | [ (if ($now - $fa) >= $ttl then "1" else "0" end),
        (($w | map(.remaining_pct // 0) | min) // "" | tostring),
        (if ($w | length) == 0 then ""
         else $w | to_entries
           | map(.value as $x | "\(($x.label // "") | safe(8)) \(($x.remaining_pct // 0) | tonumber? // 0 | floor)%"
                 + (if .key == 0 then ($x.resets_at | reset_txt) else "" end))
           | join(" · ") end),
        (if ($b | type) != "object" or ($b.amount | type) != "number" then ""
         else (($b.currency // "" | tostring | ascii_upcase) as $cu | if ($cu | test("^[A-Z]{3}$")) then $cu else "" end) as $cur
           | ($b.amount | money) as $m
           | if $cur == "USD" then "$" + $m elif $cur == "CNY" then "¥" + $m
             elif $cur == "" then $m else $m + " " + $cur end end),
        (if $c.ok == false and (($w | length) > 0 or ($b | type) == "object") then "1" else "0" end)
      ] | join("\u001f")'

USAGE_STALE=1 USAGE_MINPCT="" USAGE_WTXT="" USAGE_BTXT="" USAGE_FLAG=0
usage_eval() {
  local line
  line=$(jq -r --argjson now "$USAGE_NOW" --argjson maxstale "${AI_USAGE_MAX_STALE:-3600}" \
    --argjson tw "${AI_USAGE_TTL_WINDOWS:-120}" --argjson tb "${AI_USAGE_TTL_BALANCE:-300}" \
    --argjson te "${AI_USAGE_TTL_ERROR:-300}" "$USAGE_EVAL_JQ" 2>/dev/null) || line=""
  USAGE_STALE=1 USAGE_MINPCT="" USAGE_WTXT="" USAGE_BTXT="" USAGE_FLAG=0
  [ -n "$line" ] || return 0
  IFS=$'\x1f' read -r USAGE_STALE USAGE_MINPCT USAGE_WTXT USAGE_BTXT USAGE_FLAG <<<"$line"
}

# usage_print [--plain] — imprime o resultado de usage_eval
usage_print() {
  local plain=0 out col
  [ "${1:-}" = --plain ] && plain=1
  [ -n "$USAGE_WTXT$USAGE_BTXT" ] || return 0
  local c_reset="" c_dim="" c_red="" c_amber="" c_green="" c_mint=""
  if [ "$plain" -eq 0 ]; then
    c_reset=$'\033[0m'; c_dim=$'\033[38;5;244m'; c_red=$'\033[38;5;203m'
    c_amber=$'\033[38;5;215m'; c_green=$'\033[38;5;121m'; c_mint=$'\033[38;5;114m'
  fi
  out=""
  if [ -n "$USAGE_WTXT" ]; then
    if [ "${USAGE_MINPCT:-100}" -lt 20 ]; then col=$c_red
    elif [ "${USAGE_MINPCT:-100}" -lt 50 ]; then col=$c_amber
    else col=$c_green; fi
    out="${col}⏳ ${USAGE_WTXT}${c_reset}"
  fi
  if [ -n "$USAGE_BTXT" ]; then
    [ -n "$out" ] && out="$out "
    out="${out}${c_mint}💰 ${USAGE_BTXT}${c_reset}"
  fi
  [ "$USAGE_FLAG" = 1 ] && out="${out}${c_dim}~${c_reset}"
  printf '%s\n' "$out"
}

# compat: usage_render [--plain] < json
usage_render() { usage_init_now; usage_eval; usage_print "$@"; }
