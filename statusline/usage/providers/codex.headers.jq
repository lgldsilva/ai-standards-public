include "norm";

# Headers do Codex (família default): x-codex-{primary,secondary}-{used-percent,window-minutes,reset-at}.
# reset-at = epoch s (parse i64 no código do Codex). Sem header de plano: plan_type só vem no corpo.
def cx_hdr($p):
  ((.["x-codex-\($p)-used-percent"] | tonumber?) // null) as $u
  | ((.["x-codex-\($p)-window-minutes"] | tonumber?) // null) as $m
  | if $u == null or $m == null then []
    else [ window($m | label_from_minutes; 100 - $u; .["x-codex-\($p)-reset-at"]) ] end;

(cx_hdr("primary") + cx_hdr("secondary")) as $w
| if ($w | length) == 0 then empty else { windows: $w } end
