# 60 — Qualidade & Segurança

Gates de qualidade que rodam no servidor do the owner. Configuráveis via `standards.env`
(copie de `standards.env.example`). **Sem as variáveis, os hooks avisam e seguem — não travam.**

## SonarQube
Análise estática + quality gate. Roda via `sonar-scanner` (ou plugin Maven/Gradle/npm) apontando
para o servidor.

```bash
# standards.env
SONAR_HOST_URL="https://sonar.homeserver.lan"   # ⚠️ confirmar host real
SONAR_TOKEN="<token>"
```

- **Quality gate "Passed" obrigatório** antes de merge na `main`.
- Zero **bugs** e **vulnerabilities** novos; **code smells** novos só com justificativa (`NOSONAR`/ADR — ver [40-engenharia.md](./40-engenharia.md#code-smells-tolerância-zero-sem-justificativa)).
- Cobertura reportada ao Sonar bate com o piso de [50-testes.md](./50-testes.md) (≥90%).

## OWASP Dependency-Check
Varre dependências por CVEs conhecidos. A base NVD é acessada **via proxy do servidor** (evita
rate limit e funciona offline da internet pública).

```bash
# standards.env
DEPCHECK_NVD_PROXY="https://depcheck.homeserver.lan"   # ⚠️ confirmar host real
DEPCHECK_FAIL_CVSS="7"                                   # falha em CVSS >= 7
```

- **Falha o build** em vulnerabilidade com **CVSS ≥ 7** (alto/crítico) sem mitigação.
- Vulnerabilidade aceita conscientemente → registrar no `dependency-check-suppression.xml` **com justificativa e link**.

## Onde os gates rodam
| Gate | pre-commit | pre-push | CI |
|---|---|---|---|
| Lint rápido | ✅ | — | ✅ |
| Testes + cobertura ≥90% | — | ✅ | ✅ |
| Sonar quality gate | — | ⚠️ opcional¹ | ✅ (bloqueante) |
| Dependency-check | — | ⚠️ opcional¹ | ✅ (bloqueante) |

¹ No `pre-push`, Sonar/depcheck rodam **se** `standards.env` estiver configurado; senão, emitem aviso.
A barreira definitiva é a **CI** — local é early-feedback.

## Princípio
Qualidade não é etapa final: é contínua. O agente que escreve o código também roda os gates
e corrige o que apontarem **antes** de pedir revisão.
