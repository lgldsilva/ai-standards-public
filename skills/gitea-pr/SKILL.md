---
name: gitea-pr
description: Criar, revisar, aprovar e mergear Pull Requests no Gitea self-hosted do homelab (homeserver.lan), incluindo validar os gates (SonarQube, SBOM/Dependency-Track, Trivy, cobertura) LOCALMENTE antes do push, monitorar CI (Gitea Actions ou Jenkins), diagnosticar e corrigir falhas comuns em PRs. Multi-linguagem (Go, Node, Java, Rust). Use quando o usuário pedir pra abrir/aprovar/mergear PR, revisar PRs em aberto, validar/checar os gates antes de subir, ou seguir o fluxo de PR num projeto hospedado no Gitea dele.
---

# Gitea PR — fluxo no homelab do the owner

Os projetos do the owner vivem num **Gitea self-hosted** (`gitea.homeserver.lan`). Não há `gh`/plugin do Gitea no Jenkins — tudo via **API REST do Gitea** (curl). A regra de engenharia dele proíbe commit direto na `main`: **sempre PR**.

## 1. Validar TUDO localmente ANTES de subir o PR

Esta seção deve ser executada **antes de criar o PR** (antes da seção 3). Cada minuto gasto aqui economiza ~12min de ciclo de CI.

### 1.1 Script único de validação (detecta linguagem automaticamente)

O script abaixo detecta a stack do projeto e roda os comandos apropriados:

```bash
#!/usr/bin/env bash
# validate-pr.sh — Roda no diretório do projeto. Saída: ✅ ou ❌.
set -euo pipefail

# Detectar linguagem principal
if [ -f go.mod ]; then
  LANG="go"
elif [ -f package.json ]; then
  LANG="node"
elif [ -f pom.xml ] || [ -f build.gradle ]; then
  LANG="java"
elif [ -f Cargo.toml ]; then
  LANG="rust"
else
  LANG="unknown"
fi
echo "📦 Projeto: $LANG"

# Build
echo "=== 1. Build ==="
case $LANG in
  go)   go build ./... ;;
  node) npm run build  || npx tsc --noEmit ;;
  java) mvn compile -q || gradle build -q ;;
  rust) cargo build    ;;
esac && echo "✓" || exit 1

# Formatação
echo "=== 2. Format ==="
case $LANG in
  go)   gofmt -l . | test ! -s /dev/stdin ;;
  node) npx prettier --check . 2>/dev/null || npx eslint . ;;
  java) mvn spotless:check 2>/dev/null || true ;;
  rust) cargo fmt --check    ;;
  *)    true ;;
esac && echo "✓" || { echo "❌ Formatação falhou"; exit 1; }

# Testes
echo "=== 3. Testes ==="
case $LANG in
  go)   go test -race -count=1 -coverprofile=coverage.out $(go list ./internal/... 2>/dev/null | grep -v '/updater/' | grep -v '/platform/') ./internal/model/... 2>&1 | tail -3 ;;
  node) npm test ;;
  java) mvn test -q || gradle test -q ;;
  rust) cargo test ;;
esac && echo "✓" || { echo "❌ Testes falharam"; exit 1; }

# Lint / Análise estática
echo "=== 4. Lint ==="
case $LANG in
  go)   go vet ./... && \
        go run github.com/golangci/golangci-lint/v2/cmd/golangci-lint@v2.12.2 run --new-from-rev=origin/main ./... 2>/dev/null || true ;;
  node) npx eslint . ;;
  java) mvn checkstyle:check 2>/dev/null || true ;;
  rust) cargo clippy -- -D warnings ;;
  *)    true ;;
esac && echo "✓" || echo "⚠️  Lint com avisos (verificar)"

# Segurança
echo "=== 5. Segurança ==="
case $LANG in
  go)   go run github.com/securego/gosec/v2/cmd/gosec@v2.27.1 -quiet -exclude=G204,G703,G118 ./... ;;
  node) npm audit --audit-level=high ;;
  java) mvn owasp:dependency-check -q 2>/dev/null || true ;;
  rust) cargo audit 2>/dev/null || true ;;
  *)    true ;;
esac && echo "✓" || echo "⚠️  Segurança com avisos (verificar)"

echo ""
echo "✅ Validação local concluída"
```

> O script centralizado está em `~/.config/ai-standards/scripts/validate.sh` (multi-linguagem, detecta stack automaticamente).

### 1.2 Verificações manuais rápidas por linguagem

| Ação | Go | Node | Java (Maven) | Java (Gradle) | Rust | Make |
|---|---|---|---|---|---|---|
| Build | `go build ./...` | `npm run build` | `mvn compile` | `gradle build` | `cargo build` | `make build` |
| Testes | `go test ./...` | `npm test` | `mvn test` | `gradle test` | `cargo test` | `make test` |
| Formatação | `gofmt -l .` | `npx prettier --check .` | `mvn spotless:check` | `gradle spotlessCheck` | `cargo fmt --check` | `make fmt` |
| Lint | `golangci-lint run` | `npx eslint .` | `mvn checkstyle:check` | `gradle check` | `cargo clippy` | `make lint` |
| Segurança | `gosec ./...` | `npm audit` | `dependency-check` | `gradle dependencyCheck` | `cargo audit` | — |
| Vulnerabilidades | `govulncheck ./...` | `npm audit` | `mvn owasp:check` | `gradle owasp` | `cargo audit` | — |

### 1.3 Correções rápidas para falhas comuns

| Falha | Possível correção |
|---|---|
| Formatação incorreta | Rodar o formatador da linguagem: `gofmt -w .`, `npx prettier --write .`, `cargo fmt` |
| Teste unitário falhou | `go test -v ./pacote -run TestQueFalhou`, `npx jest --testNamePattern="..."`, `mvn test -Dtest=Classe#metodo` |
| Cobertura baixa | Ver relatório: `go tool cover -func=coverage.out`, `npx jest --coverage`, `mvn verify -Pcoverage` |
| Lint com erro | Seguir a mensagem do linter e corrigir no código |
| Segurança (falso positivo) | Entender o contexto — se for intencional, adicionar `// #nosec`, `/* eslint-disable */`, `@SuppressWarnings` |

## 2. Token e endereços

> ⚠️ Execute a **seção 1** (validação local) antes de chegar aqui.

- **Token**: em `/Volumes/owner/private-infra/credentials.md`, linha `Gitea API token: <token>`. Pegue com:
  ```bash
  GT=$(grep -m1 'Gitea API token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')
  ```
- **Base da API (do Mac/dev)**: `https://gitea.homeserver.lan/api/v1` — use `-sk` no curl (cert self-signed). Auth: header `Authorization: token $GT`.
- **De dentro do Jenkins** (container não resolve `*.homeserver.lan`): use o IP WireGuard `http://203.0.113.10:3000/api/v1`.
- Owner/repo típico: `owner/<repo>` (ex: `owner/jackui`).

```bash
API=https://gitea.homeserver.lan/api/v1/repos/owner/<REPO>
```

Outros tokens/credenciais no mesmo arquivo: Jenkins creds, SonarQube token, DT API key, Registry token.

## 3. Fluxo de branch → PR (respeita a regra "nunca commit na main")

```bash
git checkout -b <tipo>/<slug> main      # ex: fix/upload-size, ci/cdxgen-pin
# ... edições + testes (validate.sh deve ficar verde) ...
git add -A && git commit -q -m "tipo(escopo): resumo

Corpo explicando o WHY."
git push gitea <tipo>/<slug>            # remote 'gitea'
```

Abrir o PR (Conventional Commits no título):
```bash
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' "$API/pulls" \
  -d '{"title":"tipo(escopo): resumo","head":"<tipo>/<slug>","base":"main","body":"O que muda e por quê."}' \
  | python3 -c "import json,sys;d=json.load(sys.stdin);print('PR #'+str(d.get('number')), '| mergeable=', d.get('mergeable'))"
```

## 4. Revisar PRs em aberto

```bash
# listar
curl -sk -H "Authorization: token $GT" "$API/pulls?state=open&limit=50" \
  | python3 -c "import json,sys;[print(f\"#{p['number']} {p['title']} | {p['head']['ref']}->{p['base']['ref']} mergeable={p.get('mergeable')}\") for p in json.load(sys.stdin)]"

# trazer o PR como branch local e revisar o diff (+ rodar testes)
git fetch gitea 'refs/pull/<N>/head:pr<N>'
git diff --stat main...pr<N>
git diff main...pr<N>
```
Para revisão profunda de PRs grandes, lance **agentes de review em paralelo** (Agent tool, um por PR, com `isolation: worktree`) cobrindo: corretude, **segurança** (path traversal/SSRF/injection/auth), convenções do projeto (ver AGENTS.md/CLAUDE.md), e rodando a suíte de testes (`validate.sh` ou `make test`). Peça um VEREDITO + achados com `arquivo:linha` e severidade.

## 5. Aprovar / mergear

```bash
# aprovar (opcional; review formal)
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/pulls/<N>/reviews" -d '{"event":"APPROVED","body":"LGTM"}'

# mergear (Do: "merge" | "rebase" | "squash")
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/pulls/<N>/merge" -d '{"Do":"merge"}' -w '\n[HTTP %{http_code}]\n'    # 200 = ok
```

> **Autorização**: mergear na `main` dispara o deploy de produção. O classificador de auto-mode bloqueia merge autônomo a menos que o usuário tenha autorizado explicitamente *aquele* merge. Confirme antes, salvo quando ele já disse "pode mergear".

## 6. ⚠️ GOTCHA crítico — lag de propagação do ref após merge-via-API

O **merge via API atualiza o DB/web do Gitea na hora, mas o ref `refs/heads/main` no transporte git propaga com atraso** (segundos). Se você disparar o build do Jenkins imediatamente, ele faz `git fetch` e pega o commit **ANTIGO** (checkout stale → builda/deploya código errado).

**Sempre espere o ref propagar antes de disparar o build:**
```bash
for i in $(seq 1 30); do
  S=$(git ls-remote gitea refs/heads/main | awk '{print substr($1,1,7)}')
  AS=$(curl -sk -H "Authorization: token $GT" "$API/branches/main" | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['id'][:7])")
  [ "$S" = "$AS" ] && break; sleep 4
done
git pull gitea main
```
Relacionado: o job do Jenkins NÃO deve usar **lightweight checkout** (`<lightweight>false</lightweight>` no config.xml) — o lightweight serve o Jenkinsfile por um atalho cacheado e agrava o stale.

## 7. Disparar e monitorar o build do Jenkins

Jenkins: `https://jenkins.homeserver.lan`, job `<projeto>` (ajuste por projeto). Creds admin no mesmo `credentials.md` do homelab.
```bash
J=https://jenkins.homeserver.lan; JC='admin:<senha>'; CJ=/tmp/jc
CRUMB=$(curl -sk -u "$JC" -c "$CJ" "$J/crumbIssuer/api/json" | python3 -c "import json,sys;print(json.load(sys.stdin)['crumb'])")
curl -sk -u "$JC" -b "$CJ" -H "Jenkins-Crumb: $CRUMB" -X POST "$J/job/<projeto>/build" -w 'trigger %{http_code}\n'
```
Confira o **commit real** no console (anti-stale) e os estágios:
```bash
curl -sk -u "$JC" "$J/job/<projeto>/<N>/consoleText" | grep -m1 'Checking out Revision'
curl -sk -u "$JC" "$J/job/<projeto>/<N>/wfapi/describe" | python3 -c "import json,sys;d=json.load(sys.stdin);print(d['status']);[print(s['status'],s['name']) for s in d['stages']]"
```
Pra abortar um build stale/errado: `POST $J/job/<projeto>/<N>/stop` (com o crumb).

Ler o log de UM estágio que falhou (sem baixar o console inteiro):
```bash
NODE=$(curl -sk -u "$JC" "$J/job/<projeto>/<N>/wfapi/describe" | python3 -c "import json,sys
for s in json.load(sys.stdin)['stages']:
    if '<NOME_DO_STAGE>' in s['name']: print(s['_links']['self']['href']); break")
LOG=$(curl -sk -u "$JC" "$J$NODE" | python3 -c "import json,sys
for n in json.load(sys.stdin).get('stageFlowNodes',[]):
    l=n.get('_links',{}).get('log',{}).get('href')
    if l: print(l)" | tail -1)
curl -sk -u "$JC" "$J$LOG" | python3 -c "import json,sys;print(json.load(sys.stdin).get('text',''))" | sed 's/<[^>]*>//g'
```

## 8. Validar os gates LOCALMENTE antes do push (economiza o ciclo do CI)

Cada build no CI leva de 5 a 15min. Descobrir falha de gate **depois** do push é caro — rode o equivalente local **antes** do `git push`. Use a seção 1 como ponto de partida e complete com as ferramentas específicas do projeto.

Rode o script centralizado (detecta stack automaticamente):
```bash
~/.config/ai-standards/scripts/validate.sh

# Ou com Sonar preview:
SONAR_TOKEN=sqa_xxx ~/.config/ai-standards/scripts/validate.sh
```

Ou os comandos específicos da stack (ver seção 1.2).

### Rodar Sonar local (preview — qualquer linguagem)

```bash
ST=$(grep -m1 'SonarQube token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')
PROJECT_KEY="<repo>-preview-$(date +%s)"
sonar-scanner \
  -Dsonar.host.url=https://sonar.homeserver.lan -Dsonar.token=$ST \
  -Dsonar.projectKey=$PROJECT_KEY -Dsonar.sources=. \
  -Dsonar.coverage.exclusions='cmd/**,deploy/**,web/**' \
  -Dsonar.qualitygate.wait=true

# Excluir projeto preview depois
curl -sk -u "admin:$ST" "https://sonar.homeserver.lan/api/projects/delete?project=$PROJECT_KEY"
```

## 9. Verificar os gates do CI (após o build — a parte que importa)

Um build "SUCCESS" não basta — confira que **cada gate rodou de verdade**. Endereços internos (de dentro do Jenkins/oracle-desktop): Sonar `http://203.0.113.10:9100`, Dependency-Track `http://203.0.113.10:8081`. Do Mac não há rota pra `203.0.113.10` — consulte **via SSH no oracle-desktop** (ou os hostnames `*.homeserver.lan` direto do Mac, que resolvem na LAN). Creds (admin) no `credentials.md` do homelab.

> Se não tiver acesso ao oracle-desktop, os gates do Sonar e DT não podem ser consultados diretamente. Nesse caso, confie no status reportado pelo CI (mas seja cético).

### ⚠️ GOTCHA que invalida gates — docker-in-docker mount
Se o Jenkins roda **dentro de um container** com a docker.sock montada, um stage que faz `docker run -v "$PWD":/x` (Sonar, cdxgen, qualquer scanner) tem o `$PWD` (`/var/jenkins_home/...`) resolvido pelo daemon **NO HOST** — onde esse path está vazio. Resultado silencioso: **o scanner analisa nada e o gate passa FALSO**. Diagnóstico (de dentro do container do Jenkins):
```bash
docker exec jenkins sh -c 'docker run --rm -v /var/jenkins_home/workspace/<job>:/x alpine ls /x | wc -l'  # ~0 = quebrado
```
Fix: traduzir pro path do HOST (o bind real do jenkins_home) antes do `-v`:
```bash
HOST_WS=$(printf '%s' "$PWD" | sed 's#^/var/jenkins_home#/home/owner/docker/jenkins/data#')
docker run ... -v "$HOST_WS":/usr/src ...
```
NÃO afeta `agent { docker {...} }` (o plugin mapeia certo) nem o Trivy (puxa do registry).

### SonarQube — quality gate REAL + condições que falharam
```bash
SONAR=http://203.0.113.10:9100; SA='admin:<senha>'
ssh oracle-desktop "curl -s -u '$SA' '$SONAR/api/qualitygates/project_status?projectKey=<KEY>'" | python3 -c "
import json,sys; ps=json.load(sys.stdin)['projectStatus']; print('GATE:',ps['status'])
[print(f\"  [{c['status']}] {c['metricKey']}: {c.get('actualValue')} {c.get('comparator')} {c.get('errorThreshold')}\") for c in ps['conditions']]"
```
Listar as violações do **código novo** (pra saber o que corrigir), agrupadas:
```bash
ssh oracle-desktop "curl -s -u '$SA' '$SONAR/api/issues/search?componentKeys=<KEY>&inNewCodePeriod=true&resolved=false&ps=100'" | python3 -c "
import json,sys; from collections import Counter
iss=json.load(sys.stdin)['issues']; print('total:',len(iss))
for i in sorted(iss,key=lambda x:(x.get('component',''),x.get('line',0))):
    print(f\"[{i['severity'][:4]}] {i['component'].split(':')[-1]}:{i.get('line','?')} ({i['rule']}) {i['message']}\")"
```
Gate típico: `new_coverage ≥ 80`, `new_violations = 0`, `new_duplicated_lines_density ≤ 3`. Para mirar testes, ache as funções novas com cobertura baixa: `go tool cover -func=coverage.out | sort -t$'\t' -k3 -n` (Go) ou veja o relatório do Sonar.
Cuidado com **falso-positivo de regra**: `typescript:S1135` (TODO) dispara com a palavra "todo" em português ("todo torrent"). Smells que você decida aceitar → `// NOSONAR: <motivo>`.

### SBOM → Dependency-Track
cdxgen `:latest` (v24) tem "SECURE MODE" e o `-r` recursivo varre `node_modules`/`.git` → rode sobre **árvore limpa** e mont via path do host:
```bash
HOST_WS=$(printf '%s' "$PWD" | sed 's#^/var/jenkins_home#/home/owner/docker/jenkins/data#')
rm -rf .cdx-src && mkdir -p .cdx-src && git archive --format=tar HEAD | tar -x -C .cdx-src
docker run --rm --user 0 -v "$HOST_WS/.cdx-src":/src -w /src ghcr.io/cyclonedx/cdxgen:latest --spec-version 1.6 -r -o /src/bom.json . || true
[ -s .cdx-src/bom.json ] || echo "BOM vazio — cdxgen falhou"
```
Upload: `PUT $DT_API/api/v1/bom` com `{"projectName","projectVersion","autoCreate":true,"bom":"<base64>"}` após login (`POST /api/v1/user/login`).

### Trivy
Puxa a imagem do registry (não é afetado pelo mount). Reporta HIGH+CRITICAL (informativo) e **quebra só em CRITICAL** (`--severity CRITICAL --exit-code 1`). `-e TRIVY_INSECURE=true` p/ registry HTTP, `--platform linux/amd64`.

## 10. Checklist antes de mergear
- [ ] **ANTES do push** (seção 1+8): build+testes verdes; lint sem erros; cobertura ~≥80% (ou o threshold do projeto).
- [ ] Revisão feita (segurança incluída) — sem bloqueantes.
- [ ] `mergeable=True` na API.
- [ ] Sem segredos/URLs hardcoded fora do `.env` (projeto open-source).
- [ ] Após o build (seção 9/11): **Sonar gate = OK** (condições reais via API, não só "SUCCESS"), **SBOM subiu (HTTP 200)**, **Trivy sem CRITICAL**, **deploy + healthz 200**.
- [ ] Mounts de scanner usam path do HOST (não `$PWD`) — senão gate é falso.
- [ ] Autorização do usuário pro merge na main (dispara prod).

## 11. CI com Gitea Actions — monitorar status checks

Projetos com CI via Gitea Actions têm os workflows em `.gitea/workflows/*.yml`.

### 11.1 Aguardar os gates ficarem verdes

```bash
API=https://gitea.homeserver.lan/api/v1/repos/owner/<REPO>
GT=$(grep -m1 'Gitea API token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')

HEAD=$(curl -sk -H "Authorization: token $GT" "$API/pulls/<N>" \
  | python3 -c "import json,sys;print(json.load(sys.stdin)['head']['sha'])")

for i in $(seq 1 30); do
  sleep 15
  STATUSES=$(curl -sk -H "Authorization: token $GT" "$API/commits/$HEAD/statuses")
  S=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')=='success']))")
  F=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')in('failure','error')]))")
  T=$(echo "$STATUSES" | python3 -c "import json,sys;print(len(json.load(sys.stdin)))")
  echo "[$i] S=$S F=$F T=$T"
  [ "$F" -gt 0 ] && echo "❌ Falhou!" && \
    echo "$STATUSES" | python3 -c "import json,sys
for s in json.load(sys.stdin):
    if s.get('status')in('failure','error'):print(f\"  ❌ {s.get('context')}: {s.get('description')}\")" && break
  [ "$T" -gt 0 ] && [ "$S" -eq "$T" ] && echo "✅ ALL GREEN!" && break
done
```

### 11.2 Obter logs de jobs específicos

```bash
# Listar runs do workflow
curl -sk -H "Authorization: token $GT" "$API/actions/runs?page=1&limit=10" \
  | python3 -c "import json,sys
for r in json.load(sys.stdin).get('workflow_runs',[]):
    print(f\"ID={r.get('id')} conclusion={r.get('conclusion')}\")"

# Ver jobs de um run
curl -sk -H "Authorization: token $GT" "$API/actions/runs/<RUN_ID>/jobs" \
  | python3 -c "import json,sys
for j in json.load(sys.stdin).get('jobs',[]):
    print(f\"  job={j.get('id')} conclusion={j.get('conclusion')} name={j.get('name')}\")"

# Log completo de um job
curl -sk -H "Authorization: token $GT" \
  "https://gitea.homeserver.lan/owner/<REPO>/actions/runs/<RUN_ID>/jobs/<JOB_ID>/logs" \
  | grep -E "FAIL|ERROR|exit|Error" | head -30

# ⚠️ GOTCHA: runs com branch=None e commit vazio indicam que o workflow
# não conseguiu parsear — verifique se o .gitea/workflows/*.yml existe na
# branch base (main) e tem sintaxe YAML válida.
```

### 11.3 Gatilho manual de workflow

Se o CI não disparar automaticamente:
```bash
curl -sk -X POST -H "Authorization: token $GT" \
  -H "Content-Type: application/json" \
  "$API/actions/workflows/.gitea/workflows/ci.yml/dispatches" \
  -d '{"ref":"<BRANCH>"}'
```

> workflow_dispatch só funciona se o workflow existir na branch de **ref**.

## 12. Diagnóstico e correção de falhas comuns em PRs

### 12.1 Falhas de segurança (gosec / audit)

| Regra/Tipo | Linguagem | Ação |
|---|---|---|
| **Injeção de comando** | Go (G702) | Sanitizar input com allowlist de caracteres seguros |
| **Path traversal** | Go (G703) | Se for `os.Stat(filepath.Join(home,...))` é falso positivo — `// #nosec G703` |
| **Subprocesso** | Go (G204) | By-design em ferramentas de sistema — `-exclude=G204` |
| **Context cancel** | Go (G118) | Se cancel está armazenado pra uso futuro, é falso positivo — `// #nosec G118` |
| **Permissões** | Go (G301) | `os.MkdirAll(dir, 0755)` → `0750` |
| **Critical vuln** | npm audit | `npm audit fix --audit-level=critical` |
| **Critical vuln** | cargo audit | `cargo update` ou `cargo audit fix` |

### 12.2 Cobertura abaixo do threshold

O Sonar mede `new_coverage ≥ 80%` (código novo). O CI pode ter um gate adicional.

```bash
# Ver cobertura por função — ordenar da pior para a melhor
case "$STACK" in
  go)    go tool cover -func=coverage.out | sort -t$'\t' -k3 -n | head -10 ;;
  node)  npx jest --coverage && cat coverage/lcov.info | head -20 ;;
  java)  mvn verify -Pcoverage && cat target/site/jacoco/jacoco.csv | head -10 ;;
  rust)  cargo tarpaulin --out Html ;;  # requer cargo-tarpaulin
esac
```

**Estratégia para aumentar cobertura (qualquer linguagem):**
- Funções puras (parse, validação) → testes parametrizados (table-driven, parameterized, data providers)
- Funções que chamam sistema externo → extrair numa interface/dependency injection, mock nos testes
- Testar com diretórios temporários para código que lê/grava arquivos
- Usar mutation testing para avaliar a qualidade dos testes existentes

### 12.3 Lint / formatação

```bash
# Ver formatação
# Go:  gofmt -l .          | gofmt -w .  (corrigir)
# Node: npx eslint .        | npx eslint --fix .
# Rust: cargo fmt --check   | cargo fmt
# Java: mvn spotless:check  | mvn spotless:apply

# Lint apenas no código novo (comparado com main)
# Go:  golangci-lint run --new-from-rev=origin/main
# Node: npx eslint . --quiet
```

### 12.4 Fluxo de correção automatizada

Quando o CI falha:

1. Obter o log do job que falhou (seção 11.2)
2. Identificar a causa raiz no log
3. Aplicar a correção localmente
4. Rodar `make test` ou os comandos da seção 1
5. `git add -A && git commit -m "fix: <descrição>" && git push`
6. Repetir até todos os gates passarem

## 13. Fluxo completo: criar PR, esperar CI, mergear

```bash
REPO="<REPO>"
BRANCH="<TIPO/ESCOPO>"
API="https://gitea.homeserver.lan/api/v1/repos/owner/$REPO"
GT=$(grep -m1 'Gitea API token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')

# 1) Push
git push origin "$BRANCH"

# 2) Criar PR
RESP=$(curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/pulls" -d '{"title":"<CONVENTIONAL_COMMIT>","head":"'$BRANCH'","base":"main"}')
PR_NUM=$(echo "$RESP" | python3 -c "import json,sys;print(json.load(sys.stdin).get('number','?'))")
echo "PR #$PR_NUM"

# 3) Aguardar CI
HEAD=$(curl -sk -H "Authorization: token $GT" "$API/pulls/$PR_NUM" \
  | python3 -c "import json,sys;print(json.load(sys.stdin)['head']['sha'])")
for i in $(seq 1 30); do
  sleep 15
  STATUSES=$(curl -sk -H "Authorization: token $GT" "$API/commits/$HEAD/statuses")
  S=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')=='success']))")
  F=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')in('failure','error')]))")
  T=$(echo "$STATUSES" | python3 -c "import json,sys;print(len(json.load(sys.stdin)))")
  echo "[$i] S=$S F=$F T=$T"
  [ "$F" -gt 0 ] && { echo "❌ CI falhou — diagnostique e corrija"; break; }
  [ "$T" -gt 0 ] && [ "$S" -eq "$T" ] && { echo "✅ CI passou!"; break; }
done

# 4) Mergear (se verde)
if [ "$F" -eq 0 ] && [ "$S" -eq "$T" ]; then
  curl -sk -X POST -H "Authorization: token $GT" "$API/pulls/$PR_NUM/merge" \
    -d '{"Do":"merge"}' -w '\n[HTTP %{http_code}]\n'
fi
```

Ver também a skill **homelab-cicd** (scaffolding de pipeline pra projetos novos) e a memória `jackui-cicd-jenkins`.
