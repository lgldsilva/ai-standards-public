include "norm";

# rollout local: rate_limits.{primary,secondary}{used_percent,window_minutes,resets_at}
def cx_local($x):
  if ($x | type) == "object" and $x.used_percent != null and $x.window_minutes != null then
    [ window4($x.window_minutes | label_from_minutes;
              100 - ($x.used_percent | tonumber? // 0);
              $x.resets_at;
              ($x.window_minutes | tonumber? // 0) * 60) ]
  else [] end;

# wham: rate_limit.{primary,secondary}_window{used_percent,limit_window_seconds,reset_at}
def cx_wham($x):
  if ($x | type) == "object" and $x.used_percent != null and $x.limit_window_seconds != null then
    [ window4(($x.limit_window_seconds / 60) | label_from_minutes;
              100 - ($x.used_percent | tonumber? // 0);
              $x.reset_at;
              $x.limit_window_seconds) ]
  else [] end;

if .source == "local" then
  (.rate_limits // {}) as $r
  | { plan: ($r.plan_type // null),
      windows: (cx_local($r.primary) + cx_local($r.secondary)) }
else
  (.rate_limit // {}) as $r
  | { plan: (.plan_type // null),
      windows: (cx_wham($r.primary_window) + cx_wham($r.secondary_window)) }
end
