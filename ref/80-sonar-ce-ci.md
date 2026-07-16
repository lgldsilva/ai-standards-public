# 80 — Sonar Community Edition na CI (padrão org)

Padrão **obrigatório** para repositórios com quality gate Sonar no Gitea Actions,
enquanto o servidor for **Community Edition** (sem análise real de branch/PR).

Fonte: `ai-standards` → `~/.config/ai-standards/scripts/sonar/` + `~/.config/ai-standards/templates/gitea/ci-sonar-job.yml.snippet`.

## Problema

1. CE não tem PR decoration / branch analysis confiável.
2. Workarounds criam **projeto temporário** por PR e **apagám** no final.
3. Ao apagar, o dashboard some — **issues deixam de ser consultáveis**.
4. `actions/upload-artifact@v4` **não funciona** no act_runner Gitea/GHES.

## Solução (contrato)

```
scan → quality gate → export issues → (delete temp project)
                  ↘ sonar-out/*
                  ↘ PR comment + attachments
                  ↘ Actions artifact@v3 (best-effort)
```

### Artefatos estáveis (`sonar-out/`)

| Arquivo | Conteúdo |
|---------|----------|
| `sonar-report.json` | Schema `ai-standards/sonar-report@1` — QG + measures + issues |
| `sonar-report.md` | Relatório legível |
| `sonar-report.txt` | Resumo greppable |
| `sonar-report.pdf` | Opcional (`GENERATE_PDF=1` + `PDF_CMD`) |
| `sonar-report-pr{N}-{sha}.zip` | Bundle para download único |

### Onde baixar depois

1. **Anexos do PR** (principal) — API Gitea issue/comment assets  
2. **Comentário no PR** — resumo + lista de anexos  
3. **Log do job** — markdown completo  
4. **Actions artifact v3** — se o runner suportar  

## Instalação num repo

```bash
# na máquina do dev (com ai-standards atualizado)
~/.config/ai-standards/scripts/sonar/install-into-repo.sh /path/to/repo

# ou dentro do repo
cd /path/to/repo
~/.config/ai-standards/scripts/sonar/install-into-repo.sh
```

Isso copia:

- `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`
- `~/.config/ai-standards/scripts/sonar/publish-sonar-pr-artifacts.sh`
- `~/.config/ai-standards/scripts/sonar/VERSION` (provenance / commit do ai-standards)
- wrappers de compatibilidade em `~/.config/ai-standards/scripts/sonar-ephemeral.sh` e `~/.config/ai-standards/scripts/post-sonar-pr-comment.sh`

Em seguida, incorpore o snippet:

```text
templates/gitea/ci-sonar-job.yml.snippet
```

em `.gitea/workflows/ci.yml` (ajuste stack: Python/Go/Node coverage).

### Secrets / vars

| Nome | Onde | Uso |
|------|------|-----|
| `SONAR_TOKEN` | secret do repo | Autenticação Sonar |
| `SONAR_HOST_URL` | var user/org | ex. `https://sonar.homeserver.lan` |
| `SONAR_HOSTS` | var opcional | linha `/etc/hosts` se DNS do runner falhar |
| `GITEA_TOKEN` / `GITHUB_TOKEN` | secret/runner | Comentar + anexar no PR |

## Env do scanner (resumo)

Ver cabeçalho de `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`. Mínimo:

```bash
export SONAR_TOKEN=...
export PROJECT_KEY=myapp-pr-12-abc12345
export PROJECT_NAME="myapp PR #12"
export EPHEMERAL=1
export SONAR_SOURCES=src/
export COVERAGE_FILE=coverage.xml   # ou coverage.out
./scripts/sonar/sonar-ephemeral.sh
```

## Adoção por stack

| Stack | Coverage | Scanner tip |
|-------|----------|-------------|
| Python | `coverage.xml` + `sonar.python.coverage.reportPaths` (auto) | `npx sonarqube-scanner` ou `sonar-scanner` |
| Go | `coverage.out` + `sonar.go.coverage.reportPaths` | `sonar-scanner` nativo ok |
| JS/TS | `lcov.info` | set `COVERAGE_PROPERTY` se auto errar |

## Regras para agentes

1. **Não** reinventar o fluxo efêmero por projeto.
2. **Não** usar `upload-artifact@v4` neste Gitea.
3. Ao criar CI nova com Sonar CE: rodar `install-into-repo.sh` + snippet.
4. Ao atualizar o padrão: editar **ai-standards**, push, depois re-rodar install nos repos.
5. main permanente (`EPHEMERAL=0`) ainda exporta reports (histórico local do job).

## Piloto / rollout

1. **md-converter** — piloto Python (este padrão nasceu lá).
2. **semidx** — piloto Go (adaptar coverage.out; reutilizar scripts).
3. Demais repos com Sonar no CI — install + snippet.
4. Repos sem Sonar — só quando o quality gate for introduzido.

## Relação com pre-push local

`~/.config/ai-standards/scripts/validate.sh` / `validate-go.sh` já fazem preview efêmero local opcional.
A CI é a barreira definitiva e a **única** que publica artefatos no PR.

## Dual gate (fail-closed)

Sonar CE **ephemeral PR projects** frequently return:

- `projectStatus.status = OK`
- `conditions = []` (no thresholds evaluated)

while measures still show bugs, vulnerabilities, code smells, low coverage, bad ratings.

**Runtime source:** `gitea-workflows` → `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh` (also mirrored here).

The script:

1. Runs scanner with `sonar.qualitygate.wait=true`
2. Exports QG + measures + issues to `sonar-out/`
3. Fails if Sonar QG is `ERROR`/`FAILED`
4. Fails if scanner exit ≠ 0
5. **Always** evaluates local floors (`GATE_*`, defaults strict) — empty QG conditions are **not** a free pass

See `gitea-workflows` README for the full `GATE_*` table.

