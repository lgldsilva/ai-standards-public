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

## Antecipar o gate do SonarQube (local, sem esperar CI)

O ciclo CI leva ~10-15 min e a falha mais comum do Sonar é **violação em código novo**
(complexidade S3776, parâmetros S107, bugs, code smells). Para Go, antecipe com:

### 1. Complexidade cognitiva no código novo (S3776, limite 15)

```bash
# Só o que você mudou (--new-from-rev), igual ao "new code" do Sonar
go run github.com/golangci/golangci-lint/v2/cmd/golangci-lint@v2.12.2 run \
  --new-from-rev=gitea/main --enable-only=gocognit
```

### 2. Parâmetros excessivos (S107, limite 7)

```bash
# Revive: argument-limit. Agrupe params >7 num struct de opções.
go run github.com/golangci/golangci-lint/v2/cmd/golangci-lint@v2.12.2 run \
  --new-from-rev=gitea/main --enable-only=revive 2>&1 | grep "argument-limit"
```

### 3. Cobertura no código novo (new_coverage ≥ 80%)

```bash
# Gere cobertura e verifique os pacotes que você alterou
go test -coverprofile=/tmp/cov.out $(go list ./... | grep -v '/cmd/' | grep -v '/deploy/') 2>/dev/null
go tool cover -func=/tmp/cov.out | grep -E "pacote1|pacote2" | tail -5
```

### 4. Sonar real (opcional, se houver token)

```bash
# Token do SonarQube (verifique o local no seu projeto — ex: credentials.md, vault, env)
ST="<sonar-token>"
SONAR_URL="${SONAR_HOST_URL:-https://sonar.homeserver.lan}"

# Project key de preview (não polui o oficial)
npx -y sonarqube-scanner \
  -Dsonar.host.url="$SONAR_URL" \
  -Dsonar.token="$ST" \
  -Dsonar.projectKey="${PROJECT_KEY}-preview" \
  -Dsonar.qualitygate.wait=true
```

### 5. Consultar status do gate real (se já foi analisado)

```bash
# Substitua PROJECT_KEY pelo key do seu projeto no SonarQube
ST="<sonar-token>" && SONAR_URL="${SONAR_HOST_URL:-https://sonar.homeserver.lan}"
curl -sku "$ST:" "$SONAR_URL/api/qualitygates/project_status?projectKey=$PROJECT_KEY" \
  | python3 -c "import json,sys; ps=json.load(sys.stdin)['projectStatus']; print(ps['status']); [print(c) for c in ps['conditions']]"

# Listar violações no código novo:
curl -sku "$ST:" "$SONAR_URL/api/issues/search?componentKeys=$PROJECT_KEY&inNewCodePeriod=true&resolved=false" \
  | python3 -c "import json,sys; [print(i['component'],i['line'],i['rule'],i['message']) for i in json.load(sys.stdin)['issues']]"
```

**Regra prática:** antes de fazer push, rode pelo menos os passos 1 e 3. Corrija tudo o que aparecer.
Economiza o ciclo de ~12 min de CI + o loop "push → falha → corrige → push de novo".

## ⚠️ PRÉ-REQUISITO OBRIGATÓRIO: SonarQube no código alterado

**Toda sessão de codificação que produziu alterações DEVE rodar o SonarQube nos arquivos
modificados ANTES de declarar o trabalho concluído**, garantir **zero novas violações** nos
arquivos alterados e corrigir imediatamente qualquer apontamento encontrado.

Fluxo:
1. Rode o SonarQube com project key de preview (não polui o oficial):
   ```bash
   sonar-scanner -Dsonar.projectKey=<PROJETO>-preview -Dsonar.qualitygate.wait=true
   ```
2. Consulte as violações **apenas nos arquivos alterados**:
   ```bash
   curl -sku "$ST:" "$SONAR_URL/api/issues/search?componentKeys=<PROJETO>-preview&resolved=false&componentKeys=<PROJETO>-preview:<arquivos>" | python3 -c "…"
   ```
3. **Zero violações nos arquivos alterados** → ✅ trabalho concluído.
4. **Violações encontradas** → corrija, re-rode SonarQube, repita até zerar.
5. Só depois faça push / abra PR.

> ⚠️ O gate do CI (Sonar na `main`) quebra se houver violações novas. Se o agente rodar o
> SonarQube localmente nos arquivos alterados, a chance de falha no CI cai a ~zero.

## Princípio
Qualidade não é etapa final: é contínua. O agente que escreve o código também roda os gates
e corrige o que apontarem **antes** de pedir revisão.
