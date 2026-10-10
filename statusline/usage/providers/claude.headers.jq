include "norm";

# Headers unificados (chaves minúsculas). Semântica Anthropic: utilization é FRAÇÃO 0-1
# (0.23 = 23% usado; 1 = 100%). Só valores claramente percentuais (> 1.0) são tratados
# como 0-100. Ausente → sem janela.
def used_pct:
  (tonumber? // null) as $v
  | if $v == null then null
    elif $v <= 1 then $v * 100
    else $v end;

def header_window($u; $r; $label):
  (.[$u] | used_pct) as $used
  | if $used == null then empty
    else window($label; 100 - $used; .[$r]) end;

if type != "object" then empty
else
  ( [ header_window("anthropic-ratelimit-unified-5h-utilization";
                    "anthropic-ratelimit-unified-5h-reset"; "5h") ]
    + [ header_window("anthropic-ratelimit-unified-7d-utilization";
                      "anthropic-ratelimit-unified-7d-reset"; "sem") ] ) as $w
  | if ($w | length) == 0 then empty else { windows: $w } end
end
