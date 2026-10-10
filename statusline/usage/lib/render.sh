#!/usr/bin/env bash
# render.sh — cache schema v1 (stdin) → segmento de statusline.
# usage_render [--plain]
#   ⏳ 5h 77% ↻2h13 · sem 59%   💰 $12.34   (cor pelo menor restante)
# Janelas com resets_at no passado são descartadas; cache ok:false com dado
# antigo ganha o marcador "~".

usage_render() {
  local plain=0 now line minpct wtxt btxt flag col out
  [ "${1:-}" = --plain ] && plain=1
  now=$(usage_now)
  line=$(jq -r --argjson now "$now" '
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
    | [ ($c.windows // [])[] | select(.resets_at == null or .resets_at > $now) ] as $w
    | $c.balance as $b
    | [ (($w | map(.remaining_pct // 0) | min) // "" | tostring),
        (if ($w | length) == 0 then ""
         else $w | to_entries
           | map(.value as $x | "\($x.label) \($x.remaining_pct // 0)%"
                 + (if .key == 0 then ($x.resets_at | reset_txt) else "" end))
           | join(" · ") end),
        (if ($b | type) != "object" or $b.amount == null then ""
         else ($b.currency // "" | ascii_upcase) as $cur
           | ($b.amount | money) as $m
           | if $cur == "USD" then "$" + $m elif $cur == "CNY" then "¥" + $m
             elif $cur == "" then $m else $m + " " + $cur end end),
        (if $c.ok == false and (($w | length) > 0 or ($b | type) == "object") then "1" else "0" end)
      ] | join("\u001f")' 2>/dev/null) || return 0
  IFS=$'\x1f' read -r minpct wtxt btxt flag <<<"$line"
  [ -n "$wtxt$btxt" ] || return 0

  local c_reset="" c_dim="" c_red="" c_amber="" c_green="" c_mint=""
  if [ "$plain" -eq 0 ]; then
    c_reset=$'\033[0m'; c_dim=$'\033[38;5;244m'; c_red=$'\033[38;5;203m'
    c_amber=$'\033[38;5;215m'; c_green=$'\033[38;5;121m'; c_mint=$'\033[38;5;114m'
  fi
  out=""
  if [ -n "$wtxt" ]; then
    if [ "${minpct:-100}" -lt 20 ]; then col=$c_red
    elif [ "${minpct:-100}" -lt 50 ]; then col=$c_amber
    else col=$c_green; fi
    out="${col}⏳ ${wtxt}${c_reset}"
  fi
  if [ -n "$btxt" ]; then
    [ -n "$out" ] && out="$out "
    out="${out}${c_mint}💰 ${btxt}${c_reset}"
  fi
  [ "$flag" = 1 ] && out="${out}${c_dim}~${c_reset}"
  printf '%s\n' "$out"
}
