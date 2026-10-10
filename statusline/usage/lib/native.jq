# native.jq — cota nativa do payload do harness (custo zero, sem rede).
# Uso: jq -L lib --argjson now <epoch> -f native.jq  (stdin = payload)
# Claude Code: rate_limits.{five_hour,seven_day,spend_limit}.{used_percentage,resets_at}
# Antigravity: quota.<bucket>.{remaining_fraction,reset_time|reset_in_seconds}
# NUNCA copia email nem qualquer outro campo além dos acima.
include "norm";

def key_label:
  (safe_text(64) | ascii_downcase) as $k
  | if ($k | test("week")) then "sem"
    elif ($k | test("day|daily")) then "dia"
    elif ($k | test("5h|five")) then "5h"
    elif ($k | test("month")) then "mês"
    else safe_text(8) end;

def claude_windows:
  (.rate_limits | if type == "object" then . else {} end) as $r
  | [ [["five_hour", "5h"], ["seven_day", "sem"], ["spend_limit", "gasto"]][] as $p
      | $r[$p[0]] as $x
      | select(($x | type) == "object" and $x.used_percentage != null)
      | window($p[1]; 100 - ($x.used_percentage | tonumber? // 0); $x.resets_at) ];

# Os buckets do agy vêm por família de modelo (`gemini-*` para Gemini, `3p-*` para
# Claude/GPT-OSS); só os da família do modelo ativo valem. Sem modelo reconhecível,
# todos (comportamento antigo).
def antigravity_windows:
  ([ (.quota | if type == "object" then . else {} end) | to_entries[]
     | select((.value | type) == "object" and .value.remaining_fraction != null) ]) as $all
  | ((.model | if type == "object" then "\(.id // "") \(.display_name // "")" else . end)
     | if type == "string" then ascii_downcase else "" end) as $m
  | (if ($m | test("gemini")) then "gemini-"
     elif ($m | test("claude|gpt|opus|sonnet")) then "3p-"
     else "" end) as $fam
  | ([ $all[] | select($fam == "" or (.key | startswith($fam))) ]) as $sel
  | [ (if ($sel | length) > 0 then $sel else $all end)[]
      | .value as $v
      | window(.key | key_label;
               ($v.remaining_fraction | tonumber? // 0) * 100;
               ($v.reset_time // (if $v.reset_in_seconds != null then $now + ($v.reset_in_seconds | tonumber? // 0) else null end))) ];

if type != "object" then empty
else
  (claude_windows) as $c
  | (antigravity_windows) as $a
  | (if ($c | length) > 0 then $c else $a end | .[0:3]) as $w
  | if ($w | length) == 0 then empty
    else
      { v: 1,
        provider: (if ($c | length) > 0 then "claude" else "antigravity" end),
        source: "native", fetched_at: $now, ok: true, error: null,
        plan: (if (.plan_tier | type) == "string" then (.plan_tier | safe_text(32)) else null end),
        windows: $w, balance: null }
    end
end
