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

### Sonar Community Edition on CI

Homelab Sonar is **CE** (no real branch/PR analysis). Every repo with a Sonar gate
in Gitea Actions **must** follow the shared ephemeral-project + artifacts contract —
**do not reinvent per project**. Spec, scripts, and install:

| Item | Path |
|------|------|
| Spec | [ref/80-sonar-ce-ci.md](~/.config/ai-standards/ref/80-sonar-ce-ci.md) |
| Scripts | `~/.config/ai-standards/scripts/sonar/` |
| Install into repo | `~/.config/ai-standards/scripts/sonar/install-into-repo.sh <repo>` |
| CI snippet | `~/.config/ai-standards/templates/gitea/ci-sonar-job.yml.snippet` |

## OWASP Dependency-Check

Scans dependencies for known CVEs, in CI. The NVD data is cached in a runner volume and refreshed from `NVD_API_KEY` (repo secret) or the dependency-check project's public NVD datafeed.

- **Fails the build** on vulnerabilities with **CVSS ≥ 7** (high/critical) without mitigation.
- Knowingly accepted vulnerability → record in `dependency-check-suppression.xml`
  **with justification and link**.

## Where the gates run

| Gate | pre-commit | pre-push | CI |
|---|---|---|---|
| Fast lint | ✅ | — | ✅ |
| Tests + coverage ≥90% | — | ✅ | ✅ |
| Sonar quality gate | — | ⚠️ optional¹ | ✅ (blocking) |
| Dependency-check | — | — | ✅ (blocking) |

¹ On `pre-push`, Sonar is a **reminder only** — the hook checks `standards.env` and
prints a warning to run `sonar-scanner` (or the project plugin) before merge; it
does not run SonarQube itself. The definitive barrier is **CI** — local is early feedback.

> To run the gates locally in advance, execute the pre-completion checklist
> ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §2) with the commands of the project's stack
> ([stacks/](~/.config/ai-standards/stacks)).

## Principle

Quality is not a final stage: it is continuous. The agent that writes the code also runs the gates
and fixes what they point out **before** asking for review.
