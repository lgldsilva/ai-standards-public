include "norm";

# Z.ai (GLM Coding Plan). Entrada: GET /api/monitor/usage/quota/limit
#   {code, msg, success, data: {level, limits: [{type, unit, number, percentage, nextResetTime, ...}]}}
# unit × number = duração em minutos. Verificado contra nextResetTime real: 3 = horas (3×5 → "5h"),
# 6 = semanas (6×1 → "sem"), 5 = meses (5×1 → "mês"). 1 = dias é inferência (não observado).
# TOKENS_LIMIT → janela de tokens. TIME_LIMIT com usageDetails (search-prime, web-reader, zread)
# é a cota mensal de ferramentas MCP → rótulo "mcp". CREDIT_LIMIT (formato não observado) é ignorado.
# Limites sem percentage ou com unit desconhecida também são ignorados.
# remaining_pct = 100 - percentage (percentage é o consumido, em %; clamp feito por window()).

def unit_minutes:
  if . == 1 then 1440 elif . == 3 then 60 elif . == 5 then 43200 elif . == 6 then 10080 else null end;

def limit_window:
  (.unit | unit_minutes) as $u
  | select($u != null and .number != null and .percentage != null)
  | ($u * .number) as $min
  | { minutes: $min,
      win: window4((if .type == "TIME_LIMIT" and ((.usageDetails | type) == "array")
                   then "mcp" else ($min | label_from_minutes) end);
                   (100 - .percentage);
                   .nextResetTime;
                   $min * 60) };

if (.success == false) or ((.code // 200) != 200) then error("zai: resposta sem sucesso")
else
  { plan: .data.level,
    windows: ([ (.data.limits // [])[]
                | select(.type == "TOKENS_LIMIT" or .type == "TIME_LIMIT")
                | limit_window ]
              | sort_by(.minutes) | map(.win)) }
end
