# ai-standards

**A single source of truth for AI coding-agent instructions and engineering
standards**, shared across machines and harnesses via Git. One repository feeds
every agent you use — Claude Code, Codex, Gemini CLI, OpenCode, pi, Cursor,
Grok, Copilot, ZCode and more — with the same rules, the same skills and the
same git hooks.

## The problem it solves

Each agent keeps its instructions in its own location and format. Result:
duplicated knowledge, drift between agents, and no single place defining the
engineering standards. Here, **you edit in one place** and it propagates to all.

## Golden rule

> ✋ **Edit ONLY the files in this repository.**
> The copies in `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.grok/AGENTS.md`,
> `~/.gemini/GEMINI.md`, `~/.config/opencode/opencode.json` etc. are
> **generated/pointed/symlinked** by `bin/sync-agents.sh` to the canonical
> `AGENTS.md`. Editing those copies is wasted work — the next sync overwrites
> them.
>
> **Agent Skills** live under `skills/` (single source). `sync-agents.sh`
> symlinks them into each harness's skill root (only where the harness exists).
> **Do not** keep isolated skill trees under the agent homes.
>
> **Manual-only skills** carry both switches: `disable-model-invocation: true`
> in `SKILL.md` (Claude) and `allow_implicit_invocation: false` in
> `agents/openai.yaml` (Codex).

### AGENTS.md budget

`AGENTS.md` is paid on every session of every harness, so it holds rules that
change behavior and no indexes: `tests/test-docs-integrity.sh` caps it at 3 KB.
Harnesses already list skills and subagents. Details belong in `core/` or
`ref/`.

### Absolute paths (required)

Markdown links and script/skill paths **must** use the form
`~/.config/ai-standards/...` (from home). **Forbidden** `./` / `../` between
docs in this repo: some harnesses (e.g. Grok) load `AGENTS.md` via symlink at
`~/.grok/AGENTS.md` and relative paths would resolve under `~/.grok/` (which
does not exist).

## Structure

```
AGENTS.md             ← universal entry point (index)
VERSION               ← current semver (mirrored by git tags; `ai-standards version`)
.gitea/workflows/     ← CI: tests + ShellCheck on every PR/push; advisory macOS job
CHANGELOG.md          ← Keep-a-Changelog history
core/                 ← full rules — read on demand; AGENTS.md carries the essentials
ref/                  ← reference — consulted on demand (sonar-ce-ci, spec-kit, deepwork, pedido protocol, tokens, cli hygiene, ai-memory ops)
stacks/               ← language appendices — consulted on demand (java, go, react)
agents/, codex-agents/← subagent rosters (per-harness formats)
skills/               ← Agent Skills — single source; sync → agents
scripts/              ← validate.sh, validate-go.sh, sonar/ (ephemeral CE + PR artifacts), opencode-agent-transform.py, merge-config-union.py, sync-agentic-stack.sh
templates/            ← env / gitea workflow snippets, spec-kit constitution
git-hooks/            ← git hooks that ENFORCE standards (global core.hooksPath)
agent-hooks/, pi-extensions/ ← harness-side bypass guard and bridges
statusline/           ← per-harness statusline implementations
bin/                  ← automation (sync, bootstrap, update, doctor, new-worktree, install-schedule, provision-remote, network-profile, spec-init, audit-cli-binaries, rtk-wire)
tests/                ← the repo's own regression suite (bash; run tests/run.sh)
docs/, docs/adr/      ← proposals and numbered ADRs (e.g. file-size exceptions)
standards.env.example ← environment variables (Sonar, coverage); copy to standards.env (gitignored)

Private overlays (not in this repo): `setup/manifest` (per-machine bundles/
plugins), `pi-config/`, personal `core/00-perfil.md` + `core/10-memoria.md`,
homelab skills and ai-memory helper scripts. A deployment installs them from
its private repo over this tree; every reader (`manifest-lib.sh` etc.)
degrades gracefully when an overlay file is absent.
```

The numbering in `core/` and `ref/` is loose grouping by theme, not an execution
order: `NN-name.md` files are stable handles agents can cite (`core/80-ia-coding.md`
is the AI protocol; `ref/pedido.md` is the request-to-plan protocol). Unnumbered
files (`ref/pedido.md`, `ref/deepwork.md`) are equally canonical.

## Quickstart

```bash
# 1. clone into the canonical location
git clone https://gitea.internal.lgldsilva.com.br/lgldsilva/ai-standards-public.git ~/.config/ai-standards

# 2. bootstrap: global hooks + standards.env + propagate to agents
~/.config/ai-standards/bin/bootstrap.sh          # macOS/Linux
# Windows (PowerShell 5.1; pwsh also works):
# powershell -ExecutionPolicy Bypass -File %USERPROFILE%\.config\ai-standards\bin\bootstrap.ps1

# 3. (optional) edit the gate configuration
$EDITOR ~/.config/ai-standards/standards.env

# 4. verify
~/.config/ai-standards/bin/doctor.sh
```

What the bootstrap does:

1. runs `sync-agents.sh` (propagates instructions to each agent **present** on
   the machine — agents that are not installed are skipped, nothing is forced);
2. activates the global git hooks (`core.hooksPath`);
3. creates `standards.env` from the example (if it does not exist), commenting
   out the variables of optional components the machine cannot reach
   (`bin/network-profile.sh`);
4. optionally schedules an automatic `update.sh` timer (see Scheduling below).

### Adopt a subset

You do not need every harness, and you do not need to adopt everything at once:

- **Rules only**: point your agent's instruction file at `AGENTS.md` (the sync
  script does this for every harness it detects; each wiring is listed in the
  Paths table below) and ignore the rest.
- **Rules + hooks**: additionally let `bootstrap.sh` set `core.hooksPath` to
  `git-hooks/` — commits and pushes then enforce Conventional Commits, main
  protection, coverage floors and secret scanning.
- **Scheduling**: the auto-update timer is opt-out (`AIS_NO_SCHEDULE=1
  bin/bootstrap.sh`). Off by default on machines you configure manually, always
  configurable later via `bin/install-schedule.sh <when|off>`.
- **Optional integrations** (Sonar, registries) are opt-in via `standards.env`;
  absent configuration degrades to warnings, never hard failures, and CI is
  always the final barrier.

Every automation step degrades gracefully per harness and per platform: the
suite runs green with none of the optional services present.

### Prerequisites

- **bash ≥ 4** (macOS ships 3.2 — install newer via Homebrew; the sync script
  re-execs into a suitable bash when found)
- **git** (obviously), **jq** and **python3** for the sync/test tooling
- **node ≥ 22.6** only for the TS-unit part of the test suite
- optional per stack: `go`, `golangci-lint`, `gosec` (the Go gate scripts pin
  versions), `sonar-scanner` (Sonar preview), `shellcheck` (recommended)

## How the hooks work

`git-hooks/` is wired as a global `core.hooksPath`. The hooks enforce:

- Conventional Commits and main-branch protection (PR-only workflow);
- pull-before-commit (rebase on an advanced base);
- per-stack fast lint on staged files (degrades with a warning when a tool is
  missing — CI remains the final barrier);
- coverage floors on push (`COVERAGE_MIN`, default 90), scoped via
  `COVER_PKGS`;
- secret scanning (gitleaks) when available;
- **config as data**: per-repo `.ai-standards.env` files are parsed with a key
  allowlist, never sourced — a hostile committed file cannot execute code and
  cannot grant hook bypasses;
- an auditable bypass: `AI_STANDARDS_SKIP=1` works only with a human-owned
  opt-in in the **global** `standards.env` plus a ≥15-char reason. Agent-side
  `AI_STANDARDS_SKIP` exports are zeroed before the human file is read; a
  per-repo `ais.trusted=true` gate decides whether repo-tracked local hooks
  (`.husky/`, `scripts/hooks/`) run at all.

See `core/30-git-workflow.md` and `git-hooks/_lib.sh` for the full semantics,
and `tests/test-hook-config-trust.sh` for the security regression suite
(hostile config, bypass grants, trust gating, stdin repass).

## The pedido protocol

Every artifact-changing request becomes a **pedido** before implementation: a
plan with ordered priorities, restrictions, measurable targets, verification
and done-when (`ref/pedido.md`). A fresh, context-free subagent reviews the
plan and each delivery; the review loop ends only when a fresh round returns
**zero critiques** (cap 5; fallback order subagent → human → declared
self-review; an unresolved gate caps the honest status at "implemented"). The
protocol lives in `ref/pedido.md` with `core/80-ia-coding.md` §2a/§3/§5 as the
always-loaded baseline.

## Paths table (reference)

| Item | macOS / Linux | Windows | How it points to the source |
|---|---|---|---|
| Source | `~/.config/ai-standards` | `%USERPROFILE%\.config\ai-standards` | — |
| Claude | `~/.claude/CLAUDE.md` | `%USERPROFILE%\.claude\CLAUDE.md` | `@…/AGENTS.md` (import) |
| Codex | `~/.codex/AGENTS.md` | idem | `@…/AGENTS.md` (import) |
| Grok | `~/.grok/AGENTS.md` | idem | **symlink** → `AGENTS.md` (Grok does not expand `@`) |
| OpenCode | `~/.config/opencode/opencode.json[c]` | idem | `instructions: [source]` |
| Crush | `~/.config/crush/crush.json` | idem | `options.context_paths: [source]` |
| Gemini | `~/.gemini/GEMINI.md` | idem | `@…/AGENTS.md` (import) |
| Copilot CLI | `~/.copilot/copilot-instructions.md` | idem | `@…/AGENTS.md` (best-effort) |
| Qwen Code | `~/.qwen/QWEN.md` | — | `@…/AGENTS.md` (import) |
| ZCode | `~/.zcode/AGENTS.md` | — | managed block |
| Kimi CLI | `~/.kimi-code/AGENTS.md` (+ legacy `~/.kimi/`) | — | **symlink** → `AGENTS.md` |
| Kilo | `~/.config/kilo/kilo.jsonc` | — | `instructions: [source]` |
| pi | `~/.pi/agent/settings.json` | — | `instructions: "@source"` |
| Cursor | `~/.cursor/rules/ai-standards.mdc` | — | generated `alwaysApply` rule |
| Skills | roots in the Golden rule | — | **symlink** per skill → `skills/<name>` |
| Subagents | per-harness agent dirs | — | symlink or converted copy (`scripts/opencode-agent-transform.py`) |
| Codex subagents | `~/.codex/agents/` | — | copy of `codex-agents/*.toml` |
| Bypass guard | Claude, Codex, ZCode (JSON answer), Gemini, Cursor (exit 2), Antigravity (force_ask), pi (confirm prompt; blocks headless), OpenCode (deny) | — | `agent-hooks/guard-hook-bypass.py` wired by `sync-agents.sh`; pi/OpenCode via their bridges |
| Statusline | Claude, Gemini, Antigravity, Copilot, Grok, Kimi, pi, Cursor, Codex, Qwen, OpenCode | — | per-harness implementation — `statusline/README.md` |
| pi extensions | `~/.pi/agent/extensions/` | — | symlink → `pi-extensions/<name>` |
| Git hooks | `core.hooksPath → <source>/git-hooks` | idem (Git Bash) | — |

### Windows notes

`bin/sync-agents.ps1` wires instruction pointers, managed skills (directory
junctions, no admin needed), Claude/pi/opencode subagents, the Claude statusline
(via Git Bash) and the bypass guard PreToolUse hook (Claude, Codex, Gemini).
Not ported: RTK, pi extensions, per-harness statuslines, plugins,
`codex-agents`. `bootstrap.ps1` is still partial.

## Maintenance flow (GitOps)

```bash
# 1. edit a file here (e.g.: core/50-testes.md)
# 2. version it
git add . && git commit -m "docs(testes): raise minimum coverage to 92%"
git push
# 3. apply on machines
bin/update.sh             # = git pull + sync-agents.sh   (or via the timer)
```

## Commands

| Command | What it does |
|---|---|
| `bin/ai-standards <command>` | Single entry point: `new-worktree <name>`, `update`, `version`, or any `bin/<command>.sh` (symlink it onto PATH: `ln -s ~/.config/ai-standards/bin/ai-standards ~/.local/bin/`) |
| `bin/sync-agents.sh` | Propagates instructions to all present agents (idempotent) |
| `bin/sync-agents.sh --check` | Only reports drift, changes nothing (used by doctor) |
| `bin/sync-agents.sh --dry-run` | Shows what would change |
| `AIS_SYNC_ONLY="claude codex" bin/sync-agents.sh` | Sync only the listed harnesses; the rest are skipped with an explicit reason |
| `bin/doctor.sh` | Diagnosis: agents pointing to the source? hooks active? gates configured? |
| `bin/update.sh` | `git pull` (or relay update), then `sync-agents.sh`; non-zero exit on update failure |
| `bin/install-schedule.sh [--if-missing] <when>` | Schedules `update.sh`: `daily`·`weekly`·`hourly`·`<N>m`·`<N>h`·`off` |
| `bin/new-worktree.sh <name>` | Creates a worktree **always from an up-to-date base** |
| `bin/spec-init.sh [--check] [path]` | Wires spec-kit into a project (scaffold, constitution seeded from ai-standards, gate hooks) |
| `bin/bootstrap.sh` | Complete initial installation |
| `bin/provision-remote.sh <user@host>` | Puts a remote machine on the standard (relay or gitops path) |

### Scheduling

The bootstrap can schedule `update.sh` automatically — **launchd** on macOS, a
**systemd `--user` timer** on Linux (cron without systemd; the timer needs
`loginctl enable-linger` to run without a session), **Scheduled Task** on
Windows. Default: `daily` (3 AM). Configurable:

- scale: `daily` · `weekly` · `hourly` · `30m` · `6h` · `off`
- example: `bin/install-schedule.sh weekly` · adjust the hour with
  `AIS_SCHEDULE_HOUR=4`
- in bootstrap: `AIS_SCHEDULE=weekly bin/bootstrap.sh` · disable with
  `AIS_NO_SCHEDULE=1`

## Running the tests

```bash
bash tests/run.sh
```

~27 regression suites covering the hooks (config-as-data, bypass authorization,
trust gating, stdin repass), the sync idempotency, the schedule installers, the
validate gates and the statusline. The suite is self-contained: it stubs the
external services and never touches your real agent homes beyond temp dirs.

## Contributing

1. Start from an up-to-date base: `bin/new-worktree.sh <name>` (or your own
   branch from `origin/main`) — never commit to `main`.
2. Normative changes need a pedido plan (`ref/pedido.md`); a fresh blind review
   of the diff runs until zero critiques before merge.
3. `bash tests/run.sh` green locally; Conventional Commits; PR with green CI.
4. Keep `AGENTS.md` ≤ 3 KB (enforced) — details go to `core/`/`ref/`.
5. Files exceeding the size limits in `core/40-engenharia.md` need a
   `docs/adr/NNNN-*.md` justification (see ADR 0001 for an example).

## License

[Apache-2.0](LICENSE) — hooks and scripts execute code on adopter machines; the
explicit patent grant and NOTICE flow were chosen for that. Third-party vendored
skills keep their own licenses — see [NOTICE](NOTICE) and the per-skill
`SOURCE.md`/`LICENSE.txt` files under `skills/`.
