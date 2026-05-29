# 10 — Memória Persistente

Há **duas camadas de memória** disponíveis; use ambas conforme o agente suporta.

## Camada 1 — ai-memory (MCP remoto)
Servidor MCP `ai-memory` em `https://aimemory.homeserver.lan`, com lifecycle hooks que
capturam prompts e tool calls automaticamente. **Não escreva notas de rotina à mão** — os
hooks já fazem isso.

Use as ferramentas quando a conversa pedir:
- `memory_query` — quando o usuário cita trabalho anterior que você não reconhece, pergunta "já fizemos/discutimos X", ou antes de propor arquitetura (sempre cheque primeiro).
- `memory_recent` — no início de sessão ou "o que andou rolando".
- `memory_briefing` / `memory_explore` — snapshot estruturado / digest em prosa.
- `memory_handoff_accept` — "onde paramos".

> **Escopo automático:** as ferramentas se ancoram no projeto do diretório atual.
> **Não** passe `project`/`cwd` a menos que o usuário cite outro projeto pelo nome.

## Camada 2 — basic-memory (base de conhecimento)
Servidor MCP `basic-memory` com o conhecimento acumulado, sincronizado entre máquinas.

### Ao iniciar uma sessão
1. `list_memory_projects()` para ver projetos disponíveis.
2. Se o diretório atual corresponde a um projeto conhecido: `build_context("<projeto>", depth=2)`.
3. Para retomar: `recent_activity()`.

### Durante o trabalho
**Busque antes de criar** — `search_notes("<termo>")` antes de criar nota nova (evita duplicatas).

**Salve conhecimento novo quando:**
- Uma decisão técnica/de negócio for tomada.
- Um bug, gotcha ou incompatibilidade for descoberto.
- Uma regra de negócio for confirmada pelo usuário.
- Uma configuração crítica não óbvia pelo código for estabelecida.

**Não salve:** código/arquitetura já visível no repo; estado temporário da sessão; informação obtível com um `grep`.

### Formato de nota
```markdown
---
title: "Título descritivo e específico"
type: decision|feedback|project|reference|user
tags: [tag1, tag2]
---

Descrição concisa.

**Why:** Motivo/contexto da conclusão.
**How to apply:** Como usar em sessões futuras.

## Observations
- [decision] Decisão tomada #tag
- [fact] Fato relevante #tag
- [issue] Problema identificado #tag
- [requirement] Requisito do sistema #tag

## Relations
- part_of [[Projeto Pai]]
- requires [[Dependência]]
- replaces [[Abordagem Anterior]]
```

### Organização de pastas
| Pasta | Conteúdo |
|---|---|
| `claude-memory/` | Perfil do usuário, preferências gerais |
| `homelab/` | Infraestrutura, servidores, rede |
| `projects/<nome>/` | Contexto específico de cada projeto |
| `tools/` | Configurações e regras de ferramentas |

## Distinção importante
- **Memória** (esta camada) = conhecimento **dinâmico**, acumulado ao longo do tempo.
- **ai-standards** (este repositório) = padrões **estáticos** e normativos. Mudam por commit, não por conversa.
