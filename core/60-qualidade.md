# 60 — Quality & Security

Quality gates that run on the owner's server. Configurable via `standards.env`
(copy from `standards.env.example`). **Without the variables, the hooks warn and continue — they don't block.**

## SonarQube

Static analysis + quality gate. Runs via `sonar-scanner` (or Maven/Gradle/npm plugin)
pointing to the server.

- **"Passed" quality gate mandatory** before merging to `main`.
- Zero new **bugs** and **vulnerabilities**; new **code smells** only with justification
  (`NOSONAR`/ADR — see [40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md#code-smells-zero-tolerance-without-justification)).
- Coverage reported to Sonar matches the floor from [50-testes.md](~/.config/ai-standards/core/50-testes.md) (≥90%).

### Sonar Community Edition on CI (org standard)

The homelab Sonar is **CE** (without real branch/PR analysis). Every repository with a
Sonar gate in Gitea Actions **must** use the shared standard:

1. **Ephemeral** project on PR (deletes at the end)
2. **Export** issues to `sonar-out/` (JSON/MD/TXT/(PDF)) **before** deletion
3. **Downloadable artifacts** on the PR (Gitea attachments) + comment; Actions `upload-artifact@v3` best-effort
4. **Do not** use `upload-artifact@v4` (broken on Gitea/GHES)

| Item | Path |
|------|------|
| Spec | [ref/80-sonar-ce-ci.md](~/.config/ai-standards/ref/80-sonar-ce-ci.md) |
| Scripts | `~/.config/ai-standards/scripts/sonar/sonar-ephemeral.sh`, `~/.config/ai-standards/scripts/sonar/publish-sonar-pr-artifacts.sh` |
| Install into repo | `~/.config/ai-standards/scripts/sonar/install-into-repo.sh <repo>` |
| CI snippet | `~/.config/ai-standards/templates/gitea/ci-sonar-job.yml.snippet` |

Agents: **don't reinvent** the flow per project — install/update from ai-standards.
## OWASP Dependency-Check

Scans dependencies for known CVEs. The NVD database is accessed **via the server's proxy**.

- **Fails the build** on vulnerabilities with **CVSS ≥ 7** (high/critical) without mitigation.
- Knowingly accepted vulnerability → record in `dependency-check-suppression.xml`
  **with justification and link**.

## Where the gates run

| Gate | pre-commit | pre-push | CI |
|---|---|---|---|
| Fast lint | ✅ | — | ✅ |
| Tests + coverage ≥90% | — | ✅ | ✅ |
| Sonar quality gate | — | ⚠️ optional¹ | ✅ (blocking) |
| Dependency-check | — | ⚠️ optional¹ | ✅ (blocking) |

¹ On `pre-push`, Sonar/depcheck run **if** `standards.env` is configured; otherwise, they emit a warning.
The definitive barrier is **CI** — local is early feedback.

> To run the gates locally in advance, execute the pre-completion checklist
> ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md)) with the commands of the project's stack
> ([stacks/](~/.config/ai-standards/stacks)).

## Principle

Quality is not a final stage: it is continuous. The agent that writes the code also runs the gates
and fixes what they point out **before** asking for review.
