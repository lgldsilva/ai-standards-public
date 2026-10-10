include "norm";
# Saldo: prefere a entrada USD; senão a primeira. amount = total_balance (string → número).
(.balance_infos // []) as $infos
| ([$infos[] | select(.currency == "USD")] + $infos | .[0]) as $b
| ((($b.total_balance) | tonumber?) // null) as $amt
| { plan: null,
    windows: [],
    balance: (if $b == null or $amt == null then null
              else { amount: $amt, currency: $b.currency } end) }
