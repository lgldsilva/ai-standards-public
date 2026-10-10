include "norm";

# utilization = % já usado (0-100) → restante. Ausente/nulo → sem janela.
def used_window($x; $label):
  if ($x | type) == "object" and ($x.utilization != null)
  then [ window($label; 100 - ($x.utilization | (tonumber? // 0)); $x.resets_at) ]
  else [] end;

# Semanal: seven_day; se for null, a modelo-específica (opus/sonnet) de maior uso.
def weekly_window:
  ( [ .seven_day, .seven_day_opus, .seven_day_sonnet ]
    | map(select(type == "object" and .utilization != null)) ) as $c
  | if ($c | length) == 0 then []
    elif (.seven_day | type) == "object" and .seven_day.utilization != null
      then used_window(.seven_day; "sem")
    else used_window(($c | sort_by(.utilization | (tonumber? // 0)) | .[-1]); "sem")
    end;

if type != "object" then empty
else
  ( used_window(.five_hour; "5h") + weekly_window ) as $w
  | if ($w | length) == 0 then empty else { windows: $w } end
end
