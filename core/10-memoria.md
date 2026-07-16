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

## Destilar aprendizados em skills reutilizáveis

Memória guarda **fatos**; a skill `self-learning` (Claude Code) guarda **procedimentos**.
Quando uma sessão descobre um "golden path" não óbvio — um workflow que levou várias
tentativas, tooling não trivial, ou como alcançar/deployar/migrar algo — **destile-o
numa skill** (project-local ou global) para que a próxima sessão já comece sabendo.

Faça isso **proativamente**, sem esperar o usuário pedir, quando: (a) a tarefa só
funcionou após várias tentativas; (b) usou passos operacionais que você não sabia no
início; ou (c) é provável que recorra. Não destile o que já está no código, no
histórico git ou num apêndice de [stacks/](~/.config/ai-standards/stacks).

> **Regra de três camadas:** fato pontual → **ai-memory**; procedimento repetível →
> **skill** (self-learning); norma que vale para todo projeto → **ai-standards** (commit).
