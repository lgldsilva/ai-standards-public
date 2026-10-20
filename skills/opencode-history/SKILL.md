---
name: opencode-history
description: Extrair histórico de sessões, agentes, prompts, todos e diffs do opencode a partir do banco SQLite local (~/.local/share/opencode/opencode.db). Use quando o usuário pedir para investigar o que foi feito/pedido em sessões anteriores do opencode, mapear trabalho orquestrado (orchestrator/subagentes), recuperar prompts antigos, auditar entregas por projeto, ou cruzar sessões com branches/worktrees.
disable-model-invocation: true
---

# opencode-history — extrair dados do opencode

O opencode guarda TODO o histórico num SQLite: **`~/.local/share/opencode/opencode.db`**
(consulte read-only; nunca escreva nele). Use `sqlite3` direto.

## Modelo de dados (essencial)

- **`project`** — `id`, `worktree` (caminho absoluto do repo). Ache o projeto pelo path.
- **`session`** — uma sessão/tarefa. Campos-chave:
  - `id`, `project_id`, `parent_id`, `title`, `agent`, `model`, `directory`
  - `time_created`, `time_updated` — **epoch em MILISSEGUNDOS** (divida por 1000 p/ `unixepoch`)
  - `cost`, `tokens_input/output/reasoning/cache_*`
  - **`parent_id IS NULL` ⇒ sessão-pai (pedido direto do usuário)**; `parent_id` preenchido ⇒ subagente.
  - `agent` identifica o tipo: `orchestrator`, `explorer`, `fixer`, `oracle`, `designer`, `git-ops`, `build`…
- **`message`** — `id`, `session_id`, `time_created`, `data` (JSON; contém `role` user/assistant).
- **`part`** — pedaços de uma mensagem: `message_id`, `session_id`, `time_created`, `data` (JSON).
  O `data` tem `{"type":"text","text":"..."}` para texto; também há partes tipo tool/reasoning.
- **`todo`** — `session_id`, `content`, `status`, `priority`, `position` (os todos da sessão).

⚠️ **Datas são ms.** Para "desde 2026-06-26": `time_updated >= <ms>`. Converta a data alvo:
`date -j -f '%Y-%m-%d' 2026-06-26 +%s` (macOS) × 1000. Ou no SQL: `strftime('%s','2026-06-26')*1000`.
⚠️ Passe SQL em **uma linha só** — heredoc multilinha às vezes é engolido pelo wrapper de shell.

## Receitas

**ID do projeto pelo path:**
```bash
sqlite3 ~/.local/share/opencode/opencode.db "SELECT id FROM project WHERE worktree LIKE '%NOME_REPO%'"
```

**Sessões de um projeto na janela (data | agente | título):**
```bash
sqlite3 -separator ' | ' ~/.local/share/opencode/opencode.db "SELECT date(time_updated/1000,'unixepoch'), coalesce(agent,'?'), substr(title,1,90) FROM session WHERE project_id='<PID>' AND time_updated >= <MS> ORDER BY time_updated DESC"
```

**Só os pedidos diretos do usuário (sessões-pai):** adicione `AND parent_id IS NULL`.

**Primeiro prompt (texto) de uma sessão** — filtrar partes de texto via python:
```bash
sqlite3 ~/.local/share/opencode/opencode.db "SELECT data FROM part WHERE session_id='<SID>' ORDER BY time_created ASC LIMIT 8" | python3 -c "import sys,json
for l in sys.stdin:
    l=l.strip()
    if not l: continue
    try: d=json.loads(l)
    except: continue
    if d.get('type')=='text' and d.get('text'): print(d['text'][:800]); break"
```

**Todos de uma sessão (o que o agente planejou):**
```bash
sqlite3 -separator ' | ' ~/.local/share/opencode/opencode.db "SELECT status, content FROM todo WHERE session_id='<SID>' ORDER BY position"
```

**Subagentes de uma sessão-pai (a árvore de delegação):**
```bash
sqlite3 -separator ' | ' ~/.local/share/opencode/opencode.db "SELECT agent, title FROM session WHERE parent_id='<SID>' ORDER BY time_created"
```

**Custo/tokens por sessão na janela:**
```bash
sqlite3 -separator ' | ' ~/.local/share/opencode/opencode.db "SELECT date(time_updated/1000,'unixepoch'), title, round(cost,3), tokens_output FROM session WHERE project_id='<PID>' AND time_updated >= <MS> ORDER BY cost DESC"
```

## Padrão de investigação "o que foi feito/pedido"

1. `project` → ID pelo path do repo.
2. Sessões-pai (`parent_id IS NULL`) na janela = **o que o usuário pediu** (título + 1º prompt).
3. Subagentes por `parent_id` = **como foi executado** (explorers=recon, fixers=código, oracle=review).
4. **Cruze com git**: `git branch -r --no-merged origin/main` + `git worktree list` + `git stash list`
   para ver o que virou branch/worktree e o que ficou sem fechar (não-mergado / WIP / stash).

## Diretórios relacionados

- `~/.local/share/opencode/storage/` — snapshots/diffs auxiliares (`session_diff/`).
- `~/.local/share/opencode/snapshot/`, `tool-output/`, `log/` — artefatos por sessão.
- `~/.config/opencode/` — config, agents/, commands/, plugins/ (definição dos agentes, não histórico).
