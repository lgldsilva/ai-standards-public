# norm.jq — normalização compartilhada pelos providers (include "norm";).
# Compatível com jq 1.6.

# Converte epoch (s ou ms), string numérica ou ISO 8601 (frações, Z, ±hh:mm) em epoch s.
# Null-safe: entrada inválida vira null.
def to_epoch:
  if . == null then null
  elif type == "number" then (if . > 1e12 then (. / 1000 | floor) else floor end)
  elif type == "string" then
    if test("^\\s*[0-9]+(\\.[0-9]+)?\\s*$") then (tonumber | to_epoch)
    else
      ([try capture("^\\s*(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2})[T ](?<t>[0-9]{2}:[0-9]{2}:[0-9]{2})(\\.[0-9]+)?(?<z>Z|z|[+-][0-9]{2}:?[0-9]{2})?\\s*$") catch empty] | .[0]) as $m
      | if $m == null then null
        else
          (($m.d + "T" + $m.t + "Z") | try fromdateiso8601 catch null) as $base
          | if $base == null then null
            else
              (if ($m.z == null) or ($m.z == "Z") or ($m.z == "z") then 0
               else ($m.z | gsub(":"; "")) as $z
                 | (($z[1:3] | tonumber) * 3600 + ($z[3:5] | tonumber) * 60) as $off
                 | if $z[0:1] == "-" then -$off else $off end
               end) as $off
              | $base - $off
            end
        end
    end
  else null end;

# Minutos da janela → rótulo curto (5h, dia, sem, mês, <n>h, <n>d). Aceita "monthly".
def label_from_minutes:
  if type == "string" then
    (ascii_downcase) as $s
    | if ($s | test("month")) then "mês"
      elif ($s | test("week")) then "sem"
      elif ($s | test("day|daily")) then "dia"
      else (tonumber? // null) | label_from_minutes end
  elif type != "number" then null
  elif . >= 40320 and . <= 44640 then "mês"
  elif . == 10080 then "sem"
  elif . == 1440 then "dia"
  elif . < 60 then "\(floor)m"
  elif . < 1440 then "\(. / 60 | floor)h"
  else "\(. / 1440 | floor)d" end;

def clamp_pct:
  if . == null then null
  else (if . < 0 then 0 elif . > 100 then 100 else . end) | round end;

# Texto seguro para o terminal: sem controles C0/DEL/C1 (nem ESC), truncado em $n caracteres.
def safe_text($n): (. // "") | tostring | explode | map(select(. >= 32 and . != 127 and (. < 128 or . > 159))) | .[0:$n] | implode;

# Duração (s) pelo rótulo: 5h, dia, sem, mês, <n>h, <n>d. Desconhecido → null.
def label_window_s:
  if type != "string" then null
  elif . == "5h" then 18000 elif . == "dia" then 86400
  elif . == "sem" then 604800 elif . == "mês" then 2592000
  elif test("^[0-9]+h$") then (.[0:-1] | tonumber) * 3600
  elif test("^[0-9]+d$") then (.[0:-1] | tonumber) * 86400
  else null end;

# Janela canônica: {label, remaining_pct (0-100 inteiro), resets_at (epoch|null), window_s? (s)}.
# window_s (duração da janela) só aparece quando conhecido; $window_s inválido/≤0 vira null.
def window4($label; $remaining_pct; $resets_at; $window_s):
  ($window_s | (tonumber? // null) | if . != null and . > 0 then floor else null end) as $ws
  | { label: ($label | safe_text(8)),
      remaining_pct: ($remaining_pct | (tonumber? // null) | clamp_pct),
      resets_at: ($resets_at | to_epoch) }
    + (if $ws != null then { window_s: $ws } else {} end);

# window sem duração explícita: deriva do rótulo.
def window($label; $remaining_pct; $resets_at):
  window4($label; $remaining_pct; $resets_at; ($label | label_window_s));
