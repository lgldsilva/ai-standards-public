include "norm";

# OpenCode Go. Entrada: GET /zen/go/v1/usage (observada em 2026-10-10):
#   {"usage":{"rolling":{"status":"ok","percent":5,"resetsAt":"2026-10-10T04:23:21.000Z"},
#             "weekly":{...},"monthly":{...}}}
# percent = consumido em % (0-100; fracionário aceito). Mapeamento: rolling = 5h (doc oficial:
# 5h = 20% do limite mensal), weekly = sem, monthly = mês. remaining_pct = 100 - percent
# (clamp feito por window()). `status` não é usado: o percent válido basta. Janela ausente é
# omitida; resposta sem `usage` é erro de parse.

def win($label; $key):
  .usage[$key] | select(. != null)
  | window($label; (100 - (.percent | tonumber? // empty)); .resetsAt);

if (.usage | type) != "object" then error("opencode-go: resposta sem usage")
else
  { windows: [ win("5h"; "rolling"), win("sem"; "weekly"), win("mês"; "monthly") ] }
end
