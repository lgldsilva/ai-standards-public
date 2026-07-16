# 60 — Qualidade & Segurança

Gates de qualidade que rodam no servidor do the owner. Configuráveis via `standards.env`
(copie de `standards.env.example`). **Sem as variáveis, os hooks avisam e seguem — não travam.**

## SonarQube

Análise estática + quality gate. Roda via `sonar-scanner` (ou plugin Maven/Gradle/npm)
apontando para o servidor.

- **Quality gate "Passed" obrigatório** antes de merge na `main`.
- Zero **bugs** e **vulnerabilities** novos; **code smells** novos só com justificativa
  (`NOSONAR`/ADR — ver [40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md#code-smells-tolerância-zero-sem-justificativa)).
- Cobertura reportada ao Sonar bate com o piso de [50-testes.md](~/.config/ai-standards/core/50-testes.md) (≥90%).

### Sonar Community Edition na CI (padrão org)

O Sonar do homelab é **CE** (sem branch/PR analysis real). Todo repositório com gate
Sonar no Gitea Actions **deve** usar o padrão compartilhado:

1. Projeto **efêmero** no PR (apaga ao final)
2. **Export** de issues para `sonar-out/` (JSON/MD/TXT/(PDF)) **antes** do delete
3. **Artefatos baixáveis** no PR (anexos Gitea) + comment; Actions `upload-artifact@v3` best-effort
4. **Não** usar `upload-artifact@v4` (quebrado no Gitea/GHES)

| Item | Caminho |
|------|---------|
| Spec | [ref/80-sonar-ce-ci.md](~/.config/ai-standards/ref/80-sonar-ce-ci.md) |
| Scripts | `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`, `~/.config/ai-standards/scripts/sonar/publish-sonar-pr-artifacts.sh` |
| Install no repo | `~/.config/ai-standards/scripts/sonar/install-into-repo.sh <repo>` |
| Snippet CI | `~/.config/ai-standards/templates/gitea/ci-sonar-job.yml.snippet` |

Agentes: **não reinventar** o fluxo por projeto — instalar/atualizar a partir do ai-standards.
## OWASP Dependency-Check

Varre dependências por CVEs conhecidos. A base NVD é acessada **via proxy do servidor**.

- **Falha o build** em vulnerabilidade com **CVSS ≥ 7** (alto/crítico) sem mitigação.
- Vulnerabilidade aceita conscientemente → registrar em `dependency-check-suppression.xml`
  **com justificativa e link**.

## Onde os gates rodam

| Gate | pre-commit | pre-push | CI |
|---|---|---|---|
| Lint rápido | ✅ | — | ✅ |
| Testes + cobertura ≥90% | — | ✅ | ✅ |
| Sonar quality gate | — | ⚠️ opcional¹ | ✅ (bloqueante) |
| Dependency-check | — | ⚠️ opcional¹ | ✅ (bloqueante) |

¹ No `pre-push`, Sonar/depcheck rodam **se** `standards.env` estiver configurado; senão, emitem aviso.
A barreira definitiva é a **CI** — local é early-feedback.

> Para antecipar os gates localmente, execute o checklist de pré-conclusão
> ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md)) com os comandos da stack do projeto
> ([stacks/](~/.config/ai-standards/stacks)).

## Princípio

Qualidade não é etapa final: é contínua. O agente que escreve o código também roda os gates
e corrige o que apontarem **antes** de pedir revisão.
