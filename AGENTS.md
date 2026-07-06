# AGENTS.md — Fonte Única de Instruções para Agentes de IA

> **Este é o ponto de entrada universal para QUALQUER agente** (Claude Code, Codex,
> Gemini CLI, opencode, GitHub Copilot, Crush, cagent, Cursor) que opere nas máquinas
> do the owner (`macbookpro` e `homeserver`).
>
> ⚠️ **NÃO edite as cópias deste conteúdo nos diretórios de cada agente**
> (`~/.claude/CLAUDE.md`, `~/.gemini/GEMINI.md`, etc.). Elas são **geradas**.
> A fonte da verdade é o repositório `ai-standards` (clonado em `~/.config/ai-standards`).
> Para alterar qualquer regra: edite aqui → `commit`/`push` → `ai-standards update` em cada máquina.
> Veja [README.md](./README.md).

## Como usar este conjunto de instruções

Estas regras são **normativas**: aplicam-se a todo trabalho de engenharia, salvo
exceção explícita registrada. Leia o núcleo sempre; consulte o apêndice da stack do projeto.

### Núcleo (sempre vale)
| # | Documento | Assunto |
|---|---|---|
| 00 | [core/00-perfil.md](./core/00-perfil.md) | Quem é o usuário, setup, infraestrutura |
| 10 | [core/10-memoria.md](./core/10-memoria.md) | Memória persistente (ai-memory / basic-memory) |
| 20 | [core/20-tokens.md](./core/20-tokens.md) | Economia de tokens (RTK, caveman) — opcionais |
| 30 | [core/30-git-workflow.md](./core/30-git-workflow.md) | Worktrees da main, pull-antes-do-commit, commits |
| 40 | [core/40-engenharia.md](./core/40-engenharia.md) | SOLID, anti-god-class, code smells |
| 50 | [core/50-testes.md](./core/50-testes.md) | Pirâmide de testes, mutação, PBT, ≥90% cobertura |
| 60 | [core/60-qualidade.md](./core/60-qualidade.md) | SonarQube, OWASP dependency-check, gates |
| 70 | [core/70-patterns.md](./core/70-patterns.md) | Padrões de design (GoF) e de nuvem (Azure WAF), 12-factor, observabilidade |
| 80 | [core/80-ia-coding.md](./core/80-ia-coding.md) | Protocolo de codificação assistida por IA (como o agente opera) |
| 90 | [core/90-semidx.md](./core/90-semidx.md) | Busca de Código Semântica (semidx) — skill de IA |

### Apêndices por stack (consulte o do projeto)
| Stack | Documento |
|---|---|
| Java / Spring Boot | [stacks/java.md](./stacks/java.md) |
| Go | [stacks/go.md](./stacks/go.md) |
| React / Next.js | [stacks/react.md](./stacks/react.md) |

## Princípios inegociáveis (resumo executivo)

1. **Git**: worktree sempre nasce da `main` atualizada; antes de commitar, puxe a base. Nunca commit direto na `main`. Conventional Commits.
2. **Design**: respeite SOLID; nada de god classes/funções. Toda exceção a um smell precisa de justificativa registrada no código (`NOSONAR: motivo`) ou em ADR.
3. **Testes**: pirâmide completa (unit → integração → e2e) + **mutação** + **property-based** para lógica de negócio. Cobertura **≥ 90%** (linha e branch).
4. **Qualidade**: passar no **SonarQube** (quality gate) e no **OWASP dependency-check** antes de merge. Zero vulnerabilidades de severidade alta sem mitigação documentada.
5. **Testar antes de entregar**: valide E2E (build/tests/curl/logs) antes de declarar pronto ou pedir teste manual ao usuário.

> Os hooks git em [git-hooks/](./git-hooks/) **fazem cumprir** os itens 1, 3 e 4 automaticamente em todo repositório.
