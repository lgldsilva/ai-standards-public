# statusline/ — status lines gerenciadas

Scripts de **status line** distribuídos pelo `bin/sync-agents.sh` para cada agente
presente na máquina. São a **fonte única**: nunca edite as cópias geradas
(`~/.claude/statusline-command.sh`, `~/.gemini/...`, `~/.cursor/statusline.sh`) —
edite aqui, faça commit e rode `ai-standards update` (ou `sync-agents.sh`).

## Arquivos

| Script | Agentes | Schema |
|---|---|---|
| `statusline-command.sh` | Claude Code, Gemini CLI, Antigravity CLI | schema da statusLine do Claude Code (`.context_window.used_percentage`, `.cost.total_cost_usd`, …) — [doc](https://code.claude.com/docs/en/statusline.md) |
| `statusline-cursor.sh` | Cursor CLI | schema próprio do Cursor (`.model.param_summary`, `.model.max_mode`, `.autorun`, `.vim.mode`) |

`statusline-command.sh` mostra diretório (com `~`), branch git, modelo, barra de
contexto colorida (verde/âmbar/vermelho), tokens usados/total/restante e custo da
sessão. `statusline-cursor.sh` é mais compacto e usa os campos próprios do Cursor.

## Como o sync distribui

`sync-agents.sh` (idempotente, só toca no que existe):

1. **`deploy_script`** copia o script para o caminho de cada agente, comparando
   **conteúdo** com `cmp -s` (sem drift falso). Faz backup rolante `.ais-bak` ao
   substituir.
2. **`wire_json_statusline`** garante `.statusLine` no `settings.json`
   (Claude/Gemini/Antigravity) via `jq` — **não** sobrescreve uma statusLine
   custom alheia (só (re)liga se ausente ou se já era um `statusline-command.sh`).
3. **Cursor**: o wiring vive em `~/.cursor/cli-config.json` (`Shell(...)`) — feito
   manualmente/UI; o sync só entrega o script.

## Pegadinhas resolvidas

- **Locale**: em `LC_NUMERIC=pt_BR.UTF-8`, `printf "%.Nf"`/`awk` quebram com os
  números de ponto decimal do JSON (esperam vírgula) → barra vazia (`00%`) e custo
  `$0,00`. `statusline-command.sh` força `export LC_NUMERIC=C` (só essa categoria,
  p/ preservar UTF-8 dos glyphs Nerd Font). O do Cursor evita o problema usando
  `jq … floor` em vez de `printf`.
- **Til**: `${cwd/#$home/\~}` injeta `\~` literal que o `echo -e` não converte →
  resolvido com `case` e `~` literal.
