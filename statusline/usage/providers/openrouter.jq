include "norm";
# Corpo de /credits (data.total_credits, data.total_usage) tem prioridade: saldo = créditos - uso.
# Corpo de /key (fallback): só dá saldo com limite (limit não nulo) → limit_remaining.
# Chave ilimitada sem /credits → balance null (sem plano/janela inventados).
def num: (tonumber? // null);
def money6: (. * 1000000 | round) / 1000000;
(.data // {}) as $d
| ($d.total_credits | num) as $tc
| ($d.total_usage | num) as $tu
| ($d.limit | num) as $lim
| ($d.limit_remaining | num) as $lr
| (if $tc != null and $tu != null then (($tc - $tu) | money6)
   elif $lim != null and $lr != null then ($lr | money6)
   else null end) as $amt
| { plan: null,
    windows: [],
    balance: (if $amt == null then null else { amount: $amt, currency: "USD" } end) }
