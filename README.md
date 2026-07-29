# ai-standards

**Single source of truth for instructions and engineering standards** for all AI agents
and all of the owner's projects, shared across machines via Git.

## The problem it solves

Each agent (Claude Code, Codex, Grok CLI, OpenCode, Crush, Gemini CLI, Copilot, Cursor, …)
kept its instructions in its own location and format. Result: duplicated knowledge,
drift between agents and no single place defining the engineering standards.

Here, **you edit in one place** and it propagates to all.

## Golden rule

> ✋ **Edit ONLY the files in this repository.**
> The versions in `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.grok/AGENTS.md`,
> `~/.gemini/GEMINI.md`, `~/.config/opencode/opencode.json` etc. are
> **generated/pointed/symlinked** by `bin/sync-agents.sh` to the canonical `AGENTS.md`.
> Editing those copies is wasted work — the next sync overwrites them.
>
> **Agent Skills** live under [`skills/`](./skills/) (e.g. `gitea-pr`, `homelab-cicd`).
> `sync-agents.sh` symlinks them into `~/.claude/skills/`, `~/.agents/skills/`,
> and `~/.grok/skills/`. **Do not** keep isolated skill trees under the agent homes.

### Absolute paths (required)

Markdown links and script/skill paths **must** use the form
`~/.config/ai-standards/...` (from home). **Forbidden** `./` / `../` between
docs in this repo: Grok loads `AGENTS.md` via symlink at `~/.grok/AGENTS.md` and
relative paths resolve under `~/.grok/` (which does not exist).

## Structure

```
AGENTS.md            ← universal entry point (index)
core/                ← essential — loaded by all agents in every session
ref/                 ← reference — consulted on demand (semidx, tokens, sonar-ce-ci)
stacks/              ← language appendices — consulted on demand (java, go, react)
skills/              ← Agent Skills (gitea-pr, homelab-cicd, …) — single source; sync → agents
scripts/             ← validate.sh, validate-go.sh, sonar/ (ephemeral CE + PR artifacts)
templates/           ← env / gitea workflow snippets
git-hooks/           ← git hooks that ENFORCE standards (global core.hooksPath)
bin/                 ← automation (sync, bootstrap, update, doctor, new-worktree)
standards.env.example← environment variables (Sonar/depcheck); copy to standards.env (gitignored)
```

### Sonar CE in CI (shared)

```bash
# Vendor scripts into a project (run from any machine with ai-standards):
~/.config/ai-standards/scripts/sonar/install-into-repo.sh /path/to/repo
# Spec: ref/80-sonar-ce-ci.md
# Snippet: templates/gitea/ci-sonar-job.yml.snippet
```

## Installation on a new machine

```bash
# 1. clone (adjust your Gitea URL)
git clone https://git.example.com/owner/ai-standards ~/.config/ai-standards

# 2. bootstrap: global hooks + standards.env + propagate to agents
~/.config/ai-standards/bin/bootstrap.sh          # macOS/Linux
# Windows: pwsh %USERPROFILE%\.config\ai-standards\bin\bootstrap.ps1

# 3. (optional) edit gate hosts
$EDITOR ~/.config/ai-standards/standards.env

# The bootstrap schedules the automatic pull (default: daily, 3h). To adjust:
~/.config/ai-standards/bin/install-schedule.sh weekly   # weekly
~/.config/ai-standards/bin/install-schedule.sh off      # remove
# Scales: daily | weekly | hourly | <N>m | <N>h | off
```

The `bootstrap.sh`:
1. runs `sync-agents.sh` (propagates instructions to each agent present on the machine);
2. activates the global git hooks (`core.hooksPath`);
3. creates `standards.env` from the example (if it does not exist);
4. installs cron/launchd/Scheduled Task for automatic `update.sh`.

### Verify installation

```bash
~/.config/ai-standards/bin/doctor.sh
```

Confirms: `core.hooksPath` correct, agents pointing to the source (no drift),
optional tools and gates configured.

### Paths table (reference)

| Item | macOS / Linux | Windows | How it points to the source |
|---|---|---|---|
| Source | `~/.config/ai-standards` | `%USERPROFILE%\.config\ai-standards` | — |
| Claude | `~/.claude/CLAUDE.md` | `%USERPROFILE%\.claude\CLAUDE.md` | `@…/AGENTS.md` (import) |
| Codex | `~/.codex/AGENTS.md` | idem | `@…/AGENTS.md` (import) |
| **Grok** | `~/.grok/AGENTS.md` | idem | **symlink** → `AGENTS.md` (Grok does not expand `@`) |
| OpenCode | `~/.config/opencode/opencode.json[c]` | idem | `instructions: [source]` |
| Crush | `~/.config/crush/crush.json` | idem | `options.context_paths: [source]` |
| Gemini | `~/.gemini/GEMINI.md` | idem | `@…/AGENTS.md` (import) |
| Copilot CLI | `~/.copilot/copilot-instructions.md` | idem | `@…/AGENTS.md` (best-effort) |
| Git hooks | `core.hooksPath → <source>/git-hooks` | idem (Git Bash) | — |

### Remote server (homeserver)

```bash
ssh owner@203.0.113.100 'git clone https://git.example.com/owner/ai-standards ~/.config/ai-standards && ~/.config/ai-standards/bin/bootstrap.sh'
```

## Maintenance flow (GitOps)

```bash
# 1. edit a file here (e.g.: core/50-testes.md)
# 2. version it
git add . && git commit -m "docs(testes): elevar cobertura mínima para 92%"
git push
# 3. apply on machines
ai-standards update      # = git pull + sync-agents.sh   (or via cron)
```

## Commands

| Command | What it does |
|---|---|
| `bin/sync-agents.sh` | Propagates instructions to all present agents (idempotent) |
| `bin/sync-agents.sh --check` | Only reports drift, does not change anything (used by doctor) |
| `bin/sync-agents.sh --dry-run` | Shows what would change |
| `bin/doctor.sh` | Diagnosis: agents pointing to the source? hooks active? |
| `bin/update.sh` | `git pull` + `sync-agents.sh` (scheduling target) |
| `bin/install-schedule.sh <when>` | Schedules the pull: `daily`·`weekly`·`hourly`·`<N>m`·`<N>h`·`off`. The bootstrap already calls it (`daily`) |
| `bin/new-worktree.sh <name>` | Creates worktree **always from an up-to-date `main`** |
| `bin/spec-init.sh [--check] [path]` | Wires **spec-kit** (Spec-Driven Development) into a project: scaffold, constitution seeded from ai-standards, gate hooks. See [core/85-spec-driven.md](core/85-spec-driven.md) |
| `bin/bootstrap.sh` | Complete initial installation (includes scheduling) |
| `bin/provision-remote.sh <user@host> [scale]` | Enables **GitOps** on a remote environment: read-only deploy token + credential + clone + bootstrap |

### GitOps in multiple environments
Run from a machine that already has Gitea credentials (e.g.: the Mac):
```bash
bin/provision-remote.sh owner@203.0.113.100 daily
```
Creates a dedicated **read-only** token, configures the remote to pull from Gitea, and schedules the pull.
Prerequisites on the remote: repo at `~/.config/ai-standards`, resolve `git.example.com`
(`/etc/hosts`) and trust the Gitea CA (trust store) — see the homeserver section in INSTALL.

> The `bootstrap` **schedules the pull automatically** on every machine — **launchd** on macOS, **cron** on Linux, **Scheduled Task** on Windows. Default: **`daily`** (3 AM). Configurable:
> - scale: `daily` · `weekly` · `hourly` · `30m` · `6h` · `off`
> - example: `bin/install-schedule.sh weekly` · adjust the hour with `AIS_SCHEDULE_HOUR=4`
> - in bootstrap: `AIS_SCHEDULE=weekly bin/bootstrap.sh` · disable with `AIS_NO_SCHEDULE=1`

## Covered agents

| Agent | Mechanism | Automatic? |
|---|---|---|
| Claude Code | `@import` in `~/.claude/CLAUDE.md` | ✅ |
| Codex | `@import` in `~/.codex/AGENTS.md` | ✅ |
| opencode | `instructions[]` in `opencode.jsonc` | ✅ |
| Gemini CLI | `@import` in `~/.gemini/GEMINI.md` | ✅ |
| Crush | `context_paths` (best-effort) | ⚠️ |
| GitHub Copilot CLI | `@import` in `~/.copilot/copilot-instructions.md` | ⚠️ |
| Cursor | User Rules is UI-only; per-project via `.cursor/rules/` | 📄 manual |
| cagent | store-based; no simple instruction file | 📄 manual |

## Machines

- **macbookpro** (macOS) — main development machine.
- **homeserver** (`203.0.113.100`, Linux, user `owner`) — homeserver with agents integrated with ai-memory.

Same source, same `bootstrap.sh`. Scripts are portable (`$HOME`, OS detection) and only touch the agents present on each machine.
