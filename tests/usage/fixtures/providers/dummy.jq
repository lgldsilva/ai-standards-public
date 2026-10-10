include "norm";
{ plan: .plan,
  windows: [ (.limits // [])[] | window(.minutes | label_from_minutes; .remaining; .reset) ],
  balance: (if .balance then {amount: .balance.amount, currency: .balance.currency} else null end) }
