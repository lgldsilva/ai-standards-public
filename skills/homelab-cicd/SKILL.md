---
name: homelab-cicd
description: >-
  Scaffold a CI/CD pipeline for the owner's homelab: Gitea Actions → Gitea registry →
  Watchtower auto-deploy (SonarQube, SBOM, Trivy; Jenkins decommissioned). Use
  when automating build/test/scan/deploy for apps on the homelab hosts.
disable-model-invocation: true
---

# Homelab CI/CD scaffolder

> ⚠️ **Jenkins is deactivated (2026-07).** Do **not** create Jenkins jobs, webhooks to
> `jenkins.example.com`, or new `Jenkinsfile`s. CI lives in **`.gitea/workflows/`**.
> Deploy remains pull-based: **registry + Watchtower**.

Sets up **push → Gitea Actions builds/scans/publishes → Watchtower redeploys** for a new app.

## Architecture (don't re-derive it)

```
Gitea push (PR / main) ─► Gitea Actions runner
  test → frontend build → SonarQube(quality gate) → SBOM→Dependency-Track
  → docker build → Trivy(fail on CRITICAL) → push git.example.com/<owner>/<app>:<variant>
                                                              │
                                              Watchtower @ target host ─► pull + recreate (same env)
```

Build + run are **same-arch** when the Actions runner matches the target (homelab often ARM64).
**Watchtower only swaps the image** — env/volume/port changes still need host compose + `up -d`.

## Infra reference (homelab)

| Thing | Value |
|---|---|
| CI | **Gitea Actions** (`.gitea/workflows/`) — Jenkins retired |
| Gitea + registry | `git.example.com` (push needs token scope `write:package`) |
| SonarQube | `https://sonar.example.com` (NOT sonarqube.*) |
| Dependency-Track API | `https://dependency-track-api.example.com` |
| Vault | `https://vault.example.com` (KV v2 under `secret/<app>`) |
| Build host / runner | Gitea Actions runners (was: oracle-desktop Jenkins) |
| Deploy target (media/app) | homeserver, compose under `/portainer/Files/AppData/Config/<app>/` |
| Watchtower | runs on homeserver (`homeserver`) only (auto-update) |

Servers talk over WireGuard (`203.0.113.143.x`); topology in
ai-memory `default/private-infra` → `concepts/homelab-topology.md`
(`ai-memory read-page --workspace default --project private-infra --path concepts/homelab-topology.md`). Homelab notes: `~/homelab/` on
`homeserver` (Mac: `/Volumes/owner/private-infra/` when mounted). Credentials live in Vault / `credentials.md`
— ask the user to surface a secret rather than harvesting credential files.

## Steps to scaffold for a new app

1. **Inspect the repo**: language(s), Dockerfile(s) + variants, exposed ports, test command,
   whether there's a frontend (coverage exclusion). Pick the `<app>`, `<owner>`, image
   `<variant>` (e.g. `latest`/`nvidia`).

2. **Generate `.gitea/workflows/ci.yml`** (not Jenkinsfile) — stages: test → (frontend) →
   Sonar quality gate → SBOM→Dependency-Track → docker build → Trivy (fail CRITICAL) →
   push image to Gitea registry on `main`. Reuse patterns from `updash` / modernized apps.
   Adjust: language test commands, `DOCKERFILE`, image name, sonar `projectKey`,
   `sonar.coverage.exclusions` / `COVER_PKGS`.

3. **Parametrize deploy config** so nothing machine-specific is committed: host paths/URLs
   from `.env`/env with generic defaults.

4. **Point the host compose at the registry + enable Watchtower**:
   ```yaml
   services:
     <app>:
       image: git.example.com/<owner>/<app>:<variant>
       labels: [ "com.centurylinklabs.watchtower.enable=true" ]
   ```
   Ensure the host can `docker login` the registry for pulls.

5. **Secrets**: Gitea Actions secrets / Vault as the project already does
   (`gitea_token` needs `write:package`, Sonar, DT tokens).

6. **No Jenkins webhook.** Actions run from the workflow YAML on the default branch.

7. **Write `docs/CICD.md`** documenting Actions + Watchtower + one-time host setup.

8. **Verify** locally (project `validate.sh`, sonar preview, cdxgen, trivy) before
   declaring done; confirm the Actions run on a PR is green.

## Workflow template

Prefer an existing Gitea Actions workflow in a sibling app (e.g. `updash` `.gitea/workflows/ci.yml`)
over any historical `Jenkinsfile`. Stages to preserve: tests → Sonar → SBOM/DT → image →
Trivy → registry push on `main`.

## Gotchas

- **Watchtower ≠ full deploy**: only image swap. Env/volume/port change → edit host compose.
- **Sonar gate is new-code-based**: 80% coverage on *new code* + 0 new violations. Exclude
  the frontend from coverage (`sonar.coverage.exclusions`) unless there's a JS test harness.
- **Trivy `--ignore-unfixed`**: don't block on CVEs with no upstream fix (e.g. base-image OS).
- **Go stdlib CVEs**: bump the `golang:` builder image, not just `go.mod` (stdlib ships in the
  binary; the builder version decides it).
- **Registry push** needs the Gitea token scope `write:package`, and the host needs a pull login.
