include "norm";
# Entrada: corpo de /v1/billing?format=credits (primário) ou {managementPrepaid: <saldo>} (fallback).
# Janela: creditUsagePercent → restante = 100 - uso. Rótulo: currentPeriod.type quando existe
# (USAGE_PERIOD_TYPE_WEEKLY → sem, _MONTHLY → mês, _DAILY → dia); senão pela duração do período.
# Saldo USD: prepaidBalance {val: centavos} > 0; no fallback, -total.val (negativo = crédito; >=0 = 0).
def num: if type == "number" then . elif type == "string" then (tonumber? // null) else null end;
# {val: n} (formato billing) ou valor direto; {} = sem valor
def cents: (if type == "object" then .val else . end) | num;
(.config // {}) as $cfg
| (($cfg.currentPeriod // .currentPeriod) // {}) as $p
| (($cfg.creditUsagePercent // .creditUsagePercent) | num) as $used
| ($p.start // $cfg.billingPeriodStart // .billingPeriodStart) as $start
| ($p.end // $cfg.billingPeriodEnd // .billingPeriodEnd) as $end
| (($start | to_epoch) as $s | ($end | to_epoch) as $e
   | if $s != null and $e != null and $e > $s then (($e - $s) / 60 | floor) else null end) as $mins
| (($cfg.prepaidBalance // .prepaidBalance) | cents) as $prepaid
| ((.managementPrepaid // {}).total // {} | cents) as $total
| (if ($prepaid // 0) > 0 then $prepaid / 100
   elif $total != null then (if $total < 0 then (0 - $total) / 100 else 0 end)
   else null end) as $usd
| (($cfg.subscriptionTier // .subscriptionTier) | if type == "string" and . != "" then . else null end) as $plan
| (($p.type | label_from_minutes) // ($mins | label_from_minutes) // "cota") as $label
| [ if $used != null then window4($label; 100 - $used; $end; (if $mins != null then $mins * 60 else ($label | label_window_s) end)) else empty end ] as $w
| if ($w | length) == 0 and $usd == null then empty
  else { plan: $plan, windows: $w,
         balance: (if $usd == null then null else {amount: $usd, currency: "USD"} end) }
  end
