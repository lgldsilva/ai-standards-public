# 10 — Memória Persistente

O servidor MCP `ai-memory` em `https://aimemory.homeserver.lan` captura prompts e tool
calls automaticamente. **Não escreva notas de rotina à mão** — os hooks já fazem isso.

**Uso:** `memory_query` para buscar conhecimento anterior, `memory_recent` para retomar,
`memory_write_page` quando o usuário pedir para guardar um fato duradouro,
`memory_handoff_accept` para "onde paramos" (SessionStart já consome automaticamente).

> Ferramentas se ancoram no projeto do diretório atual. **Não** passe `project`/`workspace`
> a menos que o usuário cite **outro projeto pelo nome**.
>
> **Distinção:** ai-memory = conhecimento dinâmico acumulado; ai-standards = padrões
> normativos estáticos (mudam por commit, não por conversa).
