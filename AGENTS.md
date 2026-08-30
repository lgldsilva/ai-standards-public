# AGENTS.md — Single Source of Instructions for AI Agents

> **This is the universal entry point for ANY agent** (Claude Code, Codex,
> Grok CLI, OpenCode, Crush, Gemini CLI, GitHub Copilot, Cursor, cagent) running on
> the owner's machines (`macbookpro` and `homeserver`).
>
> ⚠️ **DO NOT edit the copies/pointers in each agent's directory**
> (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.grok/AGENTS.md`, etc.).
> They are **generated/synced** by `bin/sync-agents.sh`.
> The source of truth is the `ai-standards` repository (cloned at `~/.config/ai-standards`).
> To change any rule: edit here → `commit`/`push` → `ai-standards update` on each machine.
> See [README.md](~/.config/ai-standards/README.md).
>
> ⚠️ **Links and paths in this set always use absolute form from home**
> (`~/.config/ai-standards/...`). **Do not use** `./core/...` or `../ref/...`:
> Grok (and others) read this file via **symlink** at `~/.grok/AGENTS.md`, and
> relative paths resolve from `~/.grok/` (they break).

## How to use this instruction set

These rules are **normative**: they apply to all engineering work, except where
an explicit exception is registered.

### Core (essential — load when the topic applies; agents should internalize these)

| # | Document | Subject |
| --- | --- | --- |
| 00 | [core/00-perfil.md](~/.config/ai-standards/core/00-perfil.md) | Who the user is, setup, infrastructure |
| 10 | [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md) | Persistent memory (ai-memory) + learning distillation (skill self-learning) |
| 30 | [core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) | Main worktrees, pull-before-commit, commits |
| 40 | [core/40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md) | SOLID, anti-god-class, code smells |
| 50 | [core/50-testes.md](~/.config/ai-standards/core/50-testes.md) | Test pyramid, mutation testing, PBT, ≥90% coverage |
| 60 | [core/60-qualidade.md](~/.config/ai-standards/core/60-qualidade.md) | SonarQube, OWASP dependency-check, gates |
| 80 | [core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) | AI-assisted coding protocol (how the agent operates) |
| 85 | [core/85-spec-driven.md](~/.config/ai-standards/core/85-spec-driven.md) | Spec-Driven Development (spec-kit): when it pays off, when it is overkill |
| 90 | [core/90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md) | Heavy session orchestration (orchestrator does not implement, smoke E2E, independent review) |

### Appendices (consult on demand — only when the project stack or topic matches)

| Topic | Document |
| --- | --- |
| Design / cloud patterns (vocabulary, not obligation) | [core/70-patterns.md](~/.config/ai-standards/core/70-patterns.md) |
| Java / Spring Boot | [stacks/java.md](~/.config/ai-standards/stacks/java.md) |
| Go | [stacks/go.md](~/.config/ai-standards/stacks/go.md) |
| React / Next.js | [stacks/react.md](~/.config/ai-standards/stacks/react.md) |

### References (consult on demand — tools and specific topics)

| Topic | Document |
|---|---|---|
| Semantic search (semidx) | [ref/90-semidx.md](~/.config/ai-standards/ref/90-semidx.md) |
| Sonar CE in CI (ephemeral + artifacts) | [ref/80-sonar-ce-ci.md](~/.config/ai-standards/ref/80-sonar-ce-ci.md) |
| Deepwork ops checklist | [ref/deepwork-ops.md](~/.config/ai-standards/ref/deepwork-ops.md) |
| ai-memory ops (CLI, hooks, markers, LLM) | [ref/86-ai-memory-ops.md](~/.config/ai-standards/ref/86-ai-memory-ops.md) |
| RTK and caveman (token economy) | [ref/20-tokens.md](~/.config/ai-standards/ref/20-tokens.md) |
| spec-kit ops (commands, `.specify/`, hooks, limits) | [ref/95-spec-kit.md](~/.config/ai-standards/ref/95-spec-kit.md) |

### Agent Skills (source of truth — synced into agent homes)

| Skill | Document |
| --- | --- |
| Index | [skills/README.md](~/.config/ai-standards/skills/README.md) |
| codex-security | [skills/codex-security/SKILL.md](~/.config/ai-standards/skills/codex-security/SKILL.md) |
| Council | [skills/council/SKILL.md](~/.config/ai-standards/skills/council/SKILL.md) |
| Frontend design | [skills/frontend-design/SKILL.md](~/.config/ai-standards/skills/frontend-design/SKILL.md) |
| Gitea PR | [skills/gitea-pr/SKILL.md](~/.config/ai-standards/skills/gitea-pr/SKILL.md) |
| Homelab CI/CD | [skills/homelab-cicd/SKILL.md](~/.config/ai-standards/skills/homelab-cicd/SKILL.md) |
| Model routing | [skills/model-routing/SKILL.md](~/.config/ai-standards/skills/model-routing/SKILL.md) |
| OpenCode history | [skills/opencode-history/SKILL.md](~/.config/ai-standards/skills/opencode-history/SKILL.md) |
| Project docs | [skills/project-docs/SKILL.md](~/.config/ai-standards/skills/project-docs/SKILL.md) |
| Harness task dispatch | [skills/harness-task-dispatch/SKILL.md](~/.config/ai-standards/skills/harness-task-dispatch/SKILL.md) |
| spec-kit gates | [skills/spec-kit-gates/SKILL.md](~/.config/ai-standards/skills/spec-kit-gates/SKILL.md) |
| Vercel React best practices | [skills/vercel-react-best-practices/SKILL.md](~/.config/ai-standards/skills/vercel-react-best-practices/SKILL.md) |
| Web design guidelines | [skills/web-design-guidelines/SKILL.md](~/.config/ai-standards/skills/web-design-guidelines/SKILL.md) |

> Skills are **not** maintained under `~/.claude/skills/` as independent trees.
> Edit here → `bin/sync-agents.sh` links them into Claude / agents / Grok homes
> (hardlink or symlink depending on platform).

## Non-negotiable principles (executive summary)

1. **Git**: worktree always branches from an up-to-date `main`; pull the base before committing. Never commit directly to `main`. Conventional Commits. **Forbidden** to set `AI_STANDARDS_SKIP` without explicit human authorization (see [core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §7 and [core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §2b).
2. **Design**: respect SOLID; no god classes/functions. Every exception to a smell must have a justification registered in the code (`NOSONAR: reason`) or in an ADR.
3. **Tests**: complete pyramid (unit → integration → e2e) + **mutation** + **property-based** testing for business logic. Coverage **≥ 90%** (line and branch).
4. **Quality**: pass **SonarQube** (quality gate) and **OWASP dependency-check** before merging. Zero high-severity vulnerabilities without documented mitigation.
5. **Test before delivering**: validate E2E (build/tests/curl/logs) before declaring done or requesting manual testing from the user — [core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §4.
6. **Token economy**: **use when installed** (optional *enhancements* — [ref/20-tokens.md](~/.config/ai-standards/ref/20-tokens.md)). **RTK** runs via hook when present. **caveman** compresses output if installed. Missing tool → operate normally.
7. **Smart search**: before grep/glob (which read files and cost tokens), use **semidx** (MCP `semidx_semantic_search`). Only grep if semidx lacks the project or the search is an exact literal string. Full ops: [ref/90-semidx.md](~/.config/ai-standards/ref/90-semidx.md). semidx ships its own agent skills (`semantic-search`, `auto-index`, `code-intel`, `impact-before-refactor`, `semantic-graph`, `workspace-agent`) — install/refresh per harness with `semidx skills install`.

> The git hooks in [git-hooks/](~/.config/ai-standards/git-hooks) **enforce** items 1, 3, and 4 automatically in every repository.
