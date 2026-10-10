# providers/ — contrato

Um par por provider: `<id>.sh` + `<id>.jq` (+ `<id>.headers.jq` opcional para `ingest`).

- `<id>.sh` define `provider_kind` (`windows` ou `balance`) e `provider_fetch`
  (corpo cru da API em stdout). Exit `0` ok, `3` sem credencial, outro = erro.
  Roda em subshell, sem stdin. Nunca imprima nem grave token.
- `<id>.jq` (`include "norm";`) recebe o corpo cru com `--argjson now <epoch>` e emite
  `{plan?, windows:[window("5h"; restante_pct; resets_at)], balance?:{amount,currency}}`.
  O segmento mostra o consumido de cada janela (`100 - restante_pct`, limitado a 0..100); o cache guarda `remaining_pct`.
  O core completa o schema v1 e grava o cache atomicamente (0600, dir 0700).
- `<id>.headers.jq`: mesma saída, entrada = objeto de headers (chaves minúsculas).
- Helpers: `usage_http URL [args curl]` (headers por stdin: `printf 'Authorization: Bearer %s\n' "$k" | usage_http URL`),
  `usage_cred_env VAR...`, `usage_cred_json FILE JQ_EXPR`, `usage_harness`.
- `norm.jq`: `to_epoch`, `label_from_minutes`, `clamp_pct`, `window($label;$pct;$resets)`.
- Erro grava `ok:false` (backoff de 300 s) preservando o último dado bom; sem credencial grava `error:"nocred"`.
- Testes: `tests/usage/test-<id>.sh` + `tests/usage/fixtures/<id>*.json` (sanitizados, sem segredo);
  use `AI_USAGE_HTTP` (stub), `AI_USAGE_CACHE_DIR` temporário, `AI_USAGE_BG_SYNC=1`.
