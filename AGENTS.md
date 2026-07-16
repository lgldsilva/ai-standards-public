# AGENTS.md — Fonte Única de Instruções para Agentes de IA

> **Este é o ponto de entrada universal para QUALQUER agente** (Claude Code, Codex,
> Grok CLI, OpenCode, Crush, Gemini CLI, GitHub Copilot, Cursor, cagent) que opere
> nas máquinas do the owner (`macbookpro` e `homeserver`).
>
> ⚠️ **NÃO edite as cópias/apontadores nos diretórios de cada agente**
> (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.grok/AGENTS.md`, etc.).
> Elas são **geradas/symlink** por `bin/sync-agents.sh`.
> A fonte da verdade é o repositório `ai-standards` (clonado em `~/.config/ai-standards`).
> Para alterar qualquer regra: edite aqui → `commit`/`push` → `ai-standards update` em cada máquina.
> Veja [README.md](~/.config/ai-standards/README.md).
>
> ⚠️ **Links e paths neste conjunto usam sempre forma absoluta a partir do home**
> (`~/.config/ai-standards/...`). **Não use** `./core/...` ou `../ref/...`:
> o Grok (e outros) leem este arquivo via **symlink** em `~/.grok/AGENTS.md`, e
> paths relativos resolvem a partir de `~/.grok/` (quebram).

## Como usar este conjunto de instruções

Estas regras são **normativas**: aplicam-se a todo trabalho de engenharia, salvo
exceção explícita registrada.

### Núcleo (carregado sempre — essencial para toda sessão)
| # | Documento | Assunto |
|---|---|---|
| 00 | [core/00-perfil.md](~/.config/ai-standards/core/00-perfil.md) | Quem é o usuário, setup, infraestrutura |
| 10 | [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md) | Memória persistente (ai-memory) + destilação de aprendizados (skill self-learning) |
| 30 | [core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) | Worktrees da main, pull-antes-do-commit, commits |
| 40 | [core/40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md) | SOLID, anti-god-class, code smells |
| 50 | [core/50-testes.md](~/.config/ai-standards/core/50-testes.md) | Pirâmide de testes, mutação, PBT, ≥90% cobertura |
| 60 | [core/60-qualidade.md](~/.config/ai-standards/core/60-qualidade.md) | SonarQube, OWASP dependency-check, gates |
| 70 | [core/70-patterns.md](~/.config/ai-standards/core/70-patterns.md) | Padrões de design (GoF) e de nuvem (Azure WAF), 12-factor, observabilidade |
| 80 | [core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) | Protocolo de codificação assistida por IA (como o agente opera) |
| 90 | [core/90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md) | Orquestração de sessões pesadas (orquestrador não implementa, smoke E2E, revisão independente) |

### Apêndices (consulte sob demanda — só quando a stack do projeto corresponder)
| Stack | Documento |
|---|---|
| Java / Spring Boot | [stacks/java.md](~/.config/ai-standards/stacks/java.md) |
| Go | [stacks/go.md](~/.config/ai-standards/stacks/go.md) |
| React / Next.js | [stacks/react.md](~/.config/ai-standards/stacks/react.md) |

### Referências (consulte sob demanda — ferramentas e tópicos específicos)
| Tópico | Documento |
|---|---|---|
| Busca semântica (semidx) | [ref/90-semidx.md](~/.config/ai-standards/ref/90-semidx.md) |
| Sonar CE na CI (efêmero + artefatos) | [ref/80-sonar-ce-ci.md](~/.config/ai-standards/ref/80-sonar-ce-ci.md) |
| RTK e caveman (economia de tokens) | [ref/20-tokens.md](~/.config/ai-standards/ref/20-tokens.md) |

## Princípios inegociáveis (resumo executivo)

1. **Git**: worktree sempre nasce da `main` atualizada; antes de commitar, puxe a base. Nunca commit direto na `main`. Conventional Commits. **Proibido** `AI_STANDARDS_SKIP` sem autorização humana explícita (ver [core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §7 e [core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §2b).
2. **Design**: respeite SOLID; nada de god classes/funções. Toda exceção a um smell precisa de justificativa registrada no código (`NOSONAR: motivo`) ou em ADR.
3. **Testes**: pirâmide completa (unit → integração → e2e) + **mutação** + **property-based** para lógica de negócio. Cobertura **≥ 90%** (linha e branch).
4. **Qualidade**: passar no **SonarQube** (quality gate) e no **OWASP dependency-check** antes de merge. Zero vulnerabilidades de severidade alta sem mitigação documentada.
5. **Testar antes de entregar**: valide E2E (build/tests/curl/logs) antes de declarar pronto ou pedir teste manual ao usuário.
6. **Economia de tokens**: **use quando instalados** (são *enhancements* opcionais — ver [ref/20-tokens.md](~/.config/ai-standards/ref/20-tokens.md)). **RTK** roda transparente via hook (`rtk hook claude`) quando presente — nada a fazer manualmente. **caveman** (`/caveman` no início da sessão) comprime a saída, se estiver instalado. Se uma máquina não tem a ferramenta, opere normalmente — nenhum script depende delas.
7. **Busca inteligente**: antes de grep/glob (que leem arquivos e custam tokens), use **semidx** (busca semântica via MCP `semidx_semantic_search`). Só grep se semidx não tiver o projeto indexado ou a busca for por string literal exata.

> Os hooks git em [git-hooks/](~/.config/ai-standards/git-hooks) **fazem cumprir** os itens 1, 3 e 4 automaticamente em todo repositório.
