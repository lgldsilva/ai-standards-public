include "norm";

# DeepInfra. Entrada: {checklist: GET /payment/checklist, usage: GET /payment/usage?from=current}.
#   stripe_balance < 0 = saldo pré-pago disponível → balance.amount = -stripe_balance (USD);
#   stripe_balance > 0 = valor devido → amount negativo; 0 → 0.
#   Sem janela de limite: total_cost vem em centavos e a unidade de `limit` não é documentada,
#   então um percentual (limit - gasto) / limit não é confiável. Só o saldo é exibido.
# suspended/suspend_reason não viram janela (não há campo para isso no schema v1).

def num: tonumber? // null;

(.checklist // {}) as $c
| ($c.stripe_balance | num) as $sb
| { plan: null,
    windows: [],
    balance: (if $sb == null then null
              else { amount: (0 - $sb), currency: "USD" } end) }
