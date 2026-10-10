include "norm";

# Neuralwatt. Entrada: GET /v1/quota (CodexBar docs/neuralwatt.md).
#   balance.credits_remaining_usd → saldo pré-pago em USD (não reseta; recarregado por top-up).
#   subscription.{kwh_included, kwh_used, current_period_end} → janela "kWh" (restante = 1 - used/included);
#     reset = fim do período da assinatura. subscription pode vir null: sem janela.
#   key.allowance.{limit_usd, spent_usd, period} → limite de gasto da chave; rótulo pelo period
#     (monthly → mês, weekly → sem, daily → dia; outro → "limite"); sem reset conhecido. allowance null → sem janela.

def num: tonumber? // null;

(.subscription // null) as $s
| (.key.allowance // null) as $a
| [ (if $s != null and (($s.kwh_included | num) // 0) > 0 and ($s.kwh_used | num) != null
     then window("kWh";
                 100 * (1 - (($s.kwh_used | num) / ($s.kwh_included | num)));
                 $s.current_period_end)
     else empty end),
    (if $a != null and (($a.limit_usd | num) // 0) > 0 and ($a.spent_usd | num) != null
     then window((($a.period // "") | label_from_minutes) // "limite";
                 100 * (1 - (($a.spent_usd | num) / ($a.limit_usd | num)));
                 null)
     else empty end) ] as $w
| (.balance.credits_remaining_usd | num) as $rem
| { plan: ($s.plan // null),
    windows: $w,
    balance: (if $rem == null then null
              else { amount: $rem, currency: "USD" } end) }
