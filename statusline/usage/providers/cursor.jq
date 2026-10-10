include "norm";
# Cursor (ciclo de cobrança mensal). Percentual do plano, nessa ordem (como o CodexBar):
# totalPercentUsed ("Total" da UI) → média auto/api → used/limit. Sem nada → erro (parse).
# Gasto on-demand/team ignorado: os campos de saldo vêm em centavos e sem limite útil.
(.individualUsage.plan // {}) as $p
| (if ($p.totalPercentUsed | type) == "number" then $p.totalPercentUsed
   elif (($p.autoPercentUsed | type) == "number") and (($p.apiPercentUsed | type) == "number")
     then ($p.autoPercentUsed + $p.apiPercentUsed) / 2
   elif (($p.used | type) == "number") and (($p.limit // 0) > 0)
     then $p.used / $p.limit * 100
   else null end) as $used
| if $used == null then error("cursor: sem percentual do plano") else . end
| ((.billingCycleStart | to_epoch) as $s | (.billingCycleEnd | to_epoch) as $e
   | if $s != null and $e != null and $e > $s then $e - $s else null end) as $ws
| { plan: .membershipType,
    windows: [ window4("mês"; (100 - $used); .billingCycleEnd; $ws // 2592000) ] }
