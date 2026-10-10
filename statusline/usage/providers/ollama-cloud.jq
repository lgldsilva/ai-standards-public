include "norm";

# Ollama Cloud. Entrada: GET /api/balance (observada em 2026-10-10):
#   {"included":{"balance_usd":2.49946,"allowance_usd":2.5,
#                "period":{"from":"...Z","until":"...Z"}},
#    "purchased":{"balance_usd":0}}
# Créditos incluídos: restante = balance_usd / allowance_usd (%); resets_at = period.until;
# rótulo = duração do período (31 dias → "mês"; sem período → "mês").
# Plano legado (doc oficial, sem exemplo real): included.session / included.weekly com
# remaining_percent → "sessão" e "sem". Saldo: purchased.balance_usd (USD, só créditos não
# expirados) quando > 0; senão balance null (null explícito limpa o saldo anterior).

def period_label:
  ((.period.from | to_epoch) as $f
   | (.period.until | to_epoch) as $u
   | if $f == null or $u == null then null
     else (($u - $f) / 60 | label_from_minutes) end)
  // "mês";

def period_secs:
  (.period.from | to_epoch) as $f | (.period.until | to_epoch) as $u
  | if $f == null or $u == null or $u <= $f then null else $u - $f end;

def included_window:
  select((.allowance_usd | tonumber? // 0) > 0 and (.balance_usd | tonumber? // null) != null)
  | window4(period_label;
            ((.balance_usd | tonumber) / (.allowance_usd | tonumber) * 100);
            .period.until;
            period_secs // 2592000);

def legacy_window($key; $label):
  .[$key] | select(. != null and .remaining_percent != null)
  | window($label; .remaining_percent; .resets_at);

if (.included | type) != "object" then error("ollama-cloud: resposta sem included")
else
  ((.purchased // {}).balance_usd | tonumber? // 0) as $p
  | { windows: [ (.included | included_window),
                 (.included | legacy_window("session"; "sessão")),
                 (.included | legacy_window("weekly"; "sem")) ],
      balance: (if $p > 0 then { amount: $p, currency: "USD" } else null end) }
end
