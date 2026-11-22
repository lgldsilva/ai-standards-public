# Agent Skills — single source

> **Edit skills only here** (`~/.config/ai-standards/skills/<name>/SKILL.md`).
> Entries under `~/.claude/skills/`, `~/.agents/skills/`, `~/.grok/skills/`,
> `~/.codex/skills/`, `~/.copilot/skills/` and `~/.config/opencode/skills/` are
> **symlinks** created by `bin/sync-agents.sh` (Crush reads `~/.agents/skills/`).
> OpenCode reads three of these roots, so a skill lands in only one of them:
> `~/.claude/skills/` when Claude is installed, else `~/.config/opencode/skills/`.
> Dangling links left by removed skills are pruned on every sync. Do not
> maintain parallel trees.

## Layout

```
skills/
  <name>/
    SKILL.md     ← Agent Skill frontmatter + body (required)
```

Each directory with a `SKILL.md` is managed. After `git pull` / `bootstrap` /
`update.sh`, run (or let cron run) `bin/sync-agents.sh` so every agent root
points at this tree.

## Managed skills

| Skill | Purpose |
| --- | --- |
| `codex-security` | Codex-runtime vulnerability scans on provider plans configured in pi |
| `council` | Independent subagent panel for contested decisions; synthesis preserves dissent |
| `frontend-design` | Distinctive UI/visual direction (not default templates) |
| `gitea-pr` | PRs on a self-hosted Gitea (Actions only) |
| `model-routing` | Direct vs. delegate: pick the right roster agent per task |
| `opencode-history` | Inspect OpenCode SQLite session DB |
| `project-docs` | README / ARCHITECTURE / docs tree style |
| `reviewable-commits` | Rebuild a branch/PR into logical reviewable commits (from glrodasz/dotfiles) |
| `skill-best-practices-sync` | Keep the skill-authoring rubric in sync with upstream sources |
| `skills-audit` | Audit/lint/standardize every SKILL.md against best practices + house style |
| `spec-kit-gates` | ai-standards gates at spec-kit phase boundaries |
| `vercel-react-best-practices` | React/Next.js performance patterns (Vercel) |
| `web-design-guidelines` | Web Interface Guidelines audit wrapper |

Skills listed in a deployment's private overlay (CI scaffolding, host-dispatch,
notifications) are not part of the public set.

Third-party skills installed elsewhere (e.g. `find-skills`, `self-learning`) are
**not** overwritten unless you add a same-named directory under this `skills/`.

## Adding a skill

1. Create `skills/<kebab-name>/SKILL.md` with YAML frontmatter (`name`, `description`).
2. Commit + PR to this repo.
3. On each machine: `ai-standards update` or `bin/sync-agents.sh`.

## Absolute paths

In skill bodies, prefer `~/.config/ai-standards/...` (not relative `./`) so
agents that load via symlink still resolve links correctly.
