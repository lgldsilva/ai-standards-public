# 80 — Sonar Community Edition in CI (org default)

**Required** standard for repositories with a Sonar quality gate in Gitea Actions,
while the server is **Community Edition** (without real branch/PR analysis).

Source: `ai-standards` → `~/.config/ai-standards/scripts/sonar/` + `~/.config/ai-standards/templates/gitea/ci-sonar-job.yml.snippet`.

## Problem

1. CE lacks reliable PR decoration / branch analysis.
2. Workarounds create a **temporary project** per PR and **delete it** at the end.
3. When deleted, the dashboard disappears — **issues are no longer queryable**.
4. `actions/upload-artifact@v4` **does not work** on the Gitea/GHES act_runner.

## Solution (contract)

```
scan → quality gate → export issues → (delete temp project)
                  ↘ sonar-out/*
                  ↘ PR comment + attachments
                  ↘ Actions artifact@v3 (best-effort)
```

### Stable artifacts (`sonar-out/`)

| File | Content |
|---------|----------|
| `sonar-report.json` | Schema `ai-standards/sonar-report@1` — QG + measures + issues |
| `sonar-report.md` | Human-readable report |
| `sonar-report.txt` | Greppable summary |
| `sonar-report.pdf` | Optional (`GENERATE_PDF=1` + `PDF_CMD`) |
| `sonar-report-pr{N}-{sha}.zip` | Single-download bundle |

### Where to download later

1. **PR attachments** (primary) — Gitea issue/comment assets API  
2. **PR comment** — summary + attachment list  
3. **Job log** — full markdown  
4. **Actions artifact v3** — if the runner supports it  

## Installation in a repo

```bash
# on the dev machine (with ai-standards updated)
~/.config/ai-standards/scripts/sonar/install-into-repo.sh /path/to/repo

# or inside the repo
cd /path/to/repo
~/.config/ai-standards/scripts/sonar/install-into-repo.sh
```

This copies:

- `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`
- `~/.config/ai-standards/scripts/sonar/publish-sonar-pr-artifacts.sh`
- `~/.config/ai-standards/scripts/sonar/VERSION` (provenance / ai-standards commit)
- compatibility wrappers at `~/.config/ai-standards/scripts/sonar-ephemeral.sh` and `~/.config/ai-standards/scripts/post-sonar-pr-comment.sh`

Then incorporate the snippet:

```text
templates/gitea/ci-sonar-job.yml.snippet
```

into `.gitea/workflows/ci.yml` (adjust stack: Python/Go/Node coverage).

### Secrets / vars

| Name | Where | Usage |
|------|------|-----|
| `SONAR_TOKEN` | repo secret | Sonar authentication |
| `SONAR_HOST_URL` | user/org var | e.g. `https://sonar.homeserver.lan` |
| `SONAR_HOSTS` | optional var | `/etc/hosts` line if runner DNS fails |
| `GITEA_TOKEN` / `GITHUB_TOKEN` | secret/runner | Comment + attach on PR |

## Scanner env (summary)

See the header of `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`. Minimum:

```bash
export SONAR_TOKEN=...
export PROJECT_KEY=myapp-pr-12-abc12345
export PROJECT_NAME="myapp PR #12"
export EPHEMERAL=1
export SONAR_SOURCES=src/
export COVERAGE_FILE=coverage.xml   # or coverage.out
./scripts/sonar/sonar-ephemeral.sh
```

## Adoption by stack

| Stack | Coverage | Scanner tip |
|-------|----------|-------------|
| Python | `coverage.xml` + `sonar.python.coverage.reportPaths` (auto) | `npx sonarqube-scanner` or `sonar-scanner` |
| Go | `coverage.out` + `sonar.go.coverage.reportPaths` | `sonar-scanner` native works |
| JS/TS | `lcov.info` | set `COVERAGE_PROPERTY` if auto fails |

## Rules for agents

1. **Do not** reinvent the ephemeral project flow.
2. **Do not** use `upload-artifact@v4` on this Gitea.
3. When creating new CI with Sonar CE: run `install-into-repo.sh` + snippet.
4. When updating the standard: edit **ai-standards**, push, then re-run install on repos.
5. Permanent main (`EPHEMERAL=0`) still exports reports (local job history).

## Pilot / rollout

1. **md-converter** — Python pilot (this standard originated there).
2. **semidx** — Go pilot (adapt coverage.out; reuse scripts).
3. Other repos with Sonar in CI — install + snippet.
4. Repos without Sonar — only when the quality gate is introduced.

## Relationship with pre-push local

`~/.config/ai-standards/scripts/validate.sh` / `validate-go.sh` already run an optional local ephemeral preview.
CI is the definitive barrier and the **only** one that publishes artifacts on the PR.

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

