# copilot.jq — copilot_internal/user → janela "mês" (premium requests).
# premium_interactions: remaining_pct = percent_remaining (fallback remaining/entitlement).
# Sem janela quando ilimitado ou sem cota (has_quota=false, ex.: plano com cobrança por tokens):
# exibir 0% seria alarme falso. resets_at = quota_reset_date (YYYY-MM-DD, UTC).
include "norm";
(.quota_snapshots.premium_interactions | if type == "object" then . else {} end) as $p
| (.quota_reset_date | if type == "string" then . else "" end) as $d
| (if ($d | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) then $d + "T00:00:00Z" else .quota_reset_date_utc end) as $reset
| (if $p.percent_remaining != null then $p.percent_remaining
   elif (($p.entitlement // 0) > 0) then (($p.remaining // 0) / $p.entitlement * 100)
   else null end) as $pct
| { plan: (.copilot_plan // null),
    windows: (if $p.unlimited != true and $p.has_quota != false and $pct != null
               then [ window("mês"; $pct; $reset) ] else [] end) }
