# 40 — Engenharia & Design

Regras de design que valem para qualquer linguagem.

## SOLID (com o que viola cada princípio)

| Princípio | Significa | Viola quando… |
|---|---|---|
| **S** — Single Responsibility | Uma unidade, um motivo para mudar | Uma classe faz parsing **e** persistência **e** regra de negócio |
| **O** — Open/Closed | Estender sem modificar | Cada novo caso exige editar um `switch`/`if` gigante existente |
| **L** — Liskov Substitution | Subtipo substitui o tipo base sem surpresa | Subclasse lança `UnsupportedOperation` em método herdado |
| **I** — Interface Segregation | Interfaces pequenas e específicas | Implementação obrigada a stub métodos que não usa |
| **D** — Dependency Inversion | Depender de abstrações, injetar dependências | `new ServicoConcreto()` dentro da regra de negócio (em vez de injetar) |

## Anti-god-class / anti-god-function
Limites-guia (ajustáveis por projeto, mas a violação **precisa de justificativa**):

| Métrica | Limite |
|---|---|
| Linhas por classe/módulo | ≤ ~300 |
| Linhas por método/função | ≤ ~40 |
| Parâmetros por função | ≤ 4 (acima disso, agrupe em objeto/struct) |
| Complexidade ciclomática | ≤ 10 |
| Profundidade de aninhamento | ≤ 3 |

Sintomas de god class a evitar: classe que "sabe de tudo", muitos campos não relacionados,
métodos que operam sobre subconjuntos disjuntos de campos (sinal de que são ≥2 classes).

## Code smells: tolerância zero **sem justificativa**
Não deixe smells (duplicação, código morto, números mágicos, `TODO` órfão, catch vazio,
acoplamento alto). Se um smell for **deliberado e necessário**, registre o motivo:

- No código, na linha do achado: `// NOSONAR: <motivo objetivo>` (ou `@SuppressWarnings("...") // motivo`).
- Para decisões maiores: um **ADR** (Architecture Decision Record) em `docs/adr/`.

Um smell sem justificativa é um defeito — trate como tal.

## Hooks obrigatórios
Todo repositório opera sob os git hooks deste padrão (`core.hooksPath` global). Não os
desative; se um projeto precisa de verificação extra, adicione um hook **local** que será
encadeado (veja [30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md#6-encadeamento-de-hooks)).

## Princípios complementares
- **DRY**, mas sem abstração prematura (regra de 3).
- **YAGNI** — não construa o que ninguém pediu.
- **Boundaries explícitas** — separe domínio de infraestrutura (ports & adapters / hexagonal quando fizer sentido).
- **Erros não se engolem** — trate ou propague com contexto; nunca `catch {}` silencioso.
