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
> **Agent Skills** live under [`skills/`](~/.config/ai-standards/skills/) (e.g. `gitea-pr`, `homelab-cicd`).
> `sync-agents.sh` symlinks them into `~/.claude/skills/`, `~/.grok/skills/`,
> `~/.codex/skills/`, `~/.copilot/skills/`, `~/.zcode/skills/`, `~/.pi/agent/skills/`,
> `~/.kimi-code/skills/` and `~/.config/crush/skills/` (only where the harness exists).
> OpenCode, pi and Crush also read other roots, so each skill goes to only one of them:
> OpenCode uses `~/.claude/skills/` when Claude is installed, and `~/.agents/skills/`
> gets no managed link when any of the three is present. **Do not** keep isolated skill
> trees under the agent homes.
>
> **Manual-only skills** carry both switches: `disable-model-invocation: true` in
> `SKILL.md` (Claude) and `allow_implicit_invocation: false` in `agents/openai.yaml` (Codex).

### AGENTS.md budget

`AGENTS.md` is paid on every session of every harness, so it holds rules that change
behavior and no indexes: `tests/test-docs-integrity.sh` caps it at 3 KB. Harnesses already
list skills and subagents. Details belong in `core/` or `ref/`.

Never run `ai-memory install-instructions` here or in `~`: `AGENTS.md` carries no
`ai-memory:start` block, and `bin/sync-agents.sh --check` flags it if one appears
(see [ref/86-ai-memory-ops.md](~/.config/ai-standards/ref/86-ai-memory-ops.md) §3b).

### Absolute paths (required)

Markdown links and script/skill paths **must** use the form
`~/.config/ai-standards/...` (from home). **Forbidden** `./` / `../` between
docs in this repo: Grok loads `AGENTS.md` via symlink at `~/.grok/AGENTS.md` and
relative paths resolve under `~/.grok/` (which does not exist).

## Structure

```
AGENTS.md            ← universal entry point (index)
core/                ← full rules — read on demand; AGENTS.md carries the essentials
ref/                 ← reference — consulted on demand (rtk, sonar-ce-ci, ai-memory, spec-kit, deepwork)
stacks/              ← language appendices — consulted on demand (java, go, react)
skills/              ← Agent Skills (gitea-pr, homelab-cicd, …) — single source; sync → agents
scripts/             ← validate.sh, validate-go.sh, sonar/ (ephemeral CE + PR artifacts)
templates/           ← env / gitea workflow snippets
git-hooks/           ← git hooks that ENFORCE standards (global core.hooksPath)
bin/                 ← automation (sync, bootstrap, update, doctor, new-worktree, sync-plugins, network-profile)
setup/manifest       ← what a machine of this standard has (bundles, tools, plugins, components)
standards.env.example← environment variables (Sonar, coverage); copy to standards.env (gitignored)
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
# Windows (PowerShell 5.1; pwsh also works): powershell -ExecutionPolicy Bypass -File %USERPROFILE%\.config\ai-standards\bin\bootstrap.ps1

# 3. (optional) edit gate hosts
$EDITOR ~/.config/ai-standards/standards.env

# The bootstrap schedules the automatic pull — see "GitOps in multiple environments".
```

The `bootstrap.sh`:
1. runs `sync-agents.sh` (propagates instructions to each agent present on the machine);
2. activates the global git hooks (`core.hooksPath`);
3. creates `standards.env` from the example (if it does not exist), keeping only
   the components this network reaches — see "Network profile" below;
4. installs launchd / systemd `--user` timer (cron without systemd) / Scheduled Task for automatic `update.sh`.

### Machine manifest and Claude Code plugins

[`setup/manifest`](~/.config/ai-standards/setup/manifest) lists what a machine of this
standard has: private bundles, tools, Claude Code marketplaces and plugins, the logins
offered and the internal components. `ai-auth setup` (ai-auth-relay) reads it on a new
machine; here, `sync-agents.sh` runs
[`bin/sync-plugins.sh`](~/.config/ai-standards/bin/sync-plugins.sh), which installs the
marketplaces and plugins this machine lacks with the manifest's initial state
(enabled/disabled). It never removes nor re-toggles what is already installed, an offline
failure only warns, and `--check` reports the gap as drift. `AIS_SYNC_PLUGINS=0` skips it.

### Network profile

Sonar, ai-memory and Gitea live on the LAN/WireGuard. A machine outside it
must not point the gates at hosts it cannot reach.
[`bin/network-profile.sh`](~/.config/ai-standards/bin/network-profile.sh) probes the
manifest's `component` lines (any HTTP answer counts as reachable) and prints each
component and the profile: `lan` (all), `remote` (none) or `partial`. With
`--write-env`, used by the bootstrap, it creates `standards.env` with the variables of
the unreachable components commented out. An existing `standards.env` is never touched.
`doctor.sh` shows the profile; `--cached` prints the last result without probing.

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
| Qwen Code | `~/.qwen/QWEN.md` | — | `@…/AGENTS.md` (import) |
| ZCode | `~/.zcode/AGENTS.md` | — | managed block: "read the source in full" |
| Kimi CLI | `~/.kimi-code/AGENTS.md` (+ legacy `~/.kimi/`) | — | **symlink** → `AGENTS.md` |
| Kilo | `~/.config/kilo/kilo.jsonc` | — | `instructions: [source]` |
| pi | `~/.pi/agent/settings.json` | — | `instructions: "@source"` |
| Cursor | `~/.cursor/rules/ai-standards.mdc` | — | generated `alwaysApply` rule |
| Skills | roots in the Golden rule | — | **symlink** per skill → `skills/<name>` |
| Subagents | `~/.config/opencode/agents/` · `~/.pi/agent/agents/` · `~/.claude/agents/` · `~/.zcode/agents/` · `~/.gemini/config/plugins/ai-standards/agents/` | — | opencode: relative symlink; pi/Claude/ZCode/Antigravity: converted copy (`scripts/opencode-agent-transform.py`). Claude, ZCode and Antigravity get only `devops`, `git-ops`, `librarian`, `security`, `tester` (Claude with a model tier, ZCode/Antigravity without `model`) |
| Codex subagents | `~/.codex/agents/` | — | copy of `codex-agents/*.toml`, a roster of its own |
| Bypass guard | Claude, Codex and ZCode (JSON answer), Gemini and Cursor (exit 2), Antigravity (`force_ask` JSON in plugin `hooks.json`), pi (confirm prompt; blocks headless) and OpenCode (deny) | — | `agent-hooks/guard-hook-bypass.py` wired by `sync-agents.sh`; pi and OpenCode reach it through `pi-extensions/guard-hook-bypass/guard-bridge.ts` (`pi-extensions/guard-hook-bypass`, `agent-hooks/opencode-guard` → `~/.config/opencode/plugins/ai-standards-guard`) |
| Statusline | Claude, Gemini (native), Antigravity, Copilot, Grok, Kimi, pi, Cursor, Codex (native), Qwen, OpenCode v2 | — | per-harness implementation and data-source docs — [statusline/README.md](~/.config/ai-standards/statusline/README.md) |
| pi extensions | `~/.pi/agent/extensions/` | — | symlink → `pi-extensions/<name>` |
| Git hooks | `core.hooksPath → <source>/git-hooks` | idem (Git Bash) | — |

### opencode-native preview (oc-rust)

`~/.local/bin/opencode-native` (upstream preview, Rust TUI from the `oc-rust`
branch) shares the same `~/.config/opencode/opencode.json`. What runs there:

| Piece | native TUI | native `run`/service | TS opencode 2.3.x |
|---|---|---|---|
| AGENTS.md (`instructions[]`) | ✅ | ✅ | ✅ |
| skills (`gitea-pr`, `spec-kit-gates`, …) | ✅ | ✅ | ✅ |
| managed agents (`agents/*.md`) | ✅ | ✅ | ✅ |
| ai-memory MCP (remote) | ✅ | ✅ | ✅ |
| bypass guard (`ai-standards-guard`) | ❌ (no `tui` module — skipped) | ✅ | ✅ |
| rtk shim, auto-continue, ai-memory plugin (server-side TS) | ❌ | ✅ | ✅ |
| ai-standards statusline (JS host) | ✅ (needs native ≥ native-32; native-25 crashed the JS host) | — | ✅ |
| oh-my-opencode-slim (TS TUI plugin / preset routing) | ❌ (upstream: no TS TUI plugins yet) | ❌ | ✅ |
| caveman | ❌ | ✅ | ✅ |

Notes:
- The native TUI loads only directory plugins that expose a `tui` entry; single-file
  server plugins are skipped by design. Server-role pieces still apply when the
  background service (TS `opencode serve`) owns port 4096 — the two binaries
  flip-flop ownership of the service on every launch (`version-mismatch` restart).
- `plugin[]` (v1) is deprecated and rejects object entries since 2.2.x; use the v2
  `plugins[]` key (`{package, options}`). Same for custom providers: v2 `providers`
  (`Config.ProviderEncoded`) is the live schema — `variants` became a list of
  `{id, settings}` and there is no model-level `interleaved` key (pass it via model
  `settings`). `generate-presets.py` reads both shapes.
- `zai-signed` is quota-identical to `zai-coding-plan` (same gateway + apiKey), so it
  gets no matrix routes; it exists for pi parity in the manual picker.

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
| `bin/update.sh` | `git pull` on a clone, `ai-auth setup --update` on a relay bundle (no `.git`), then `sync-agents.sh` (scheduling target) |
| `bin/install-schedule.sh [--if-missing] <when>` | Schedules `update.sh`: `daily`·`weekly`·`hourly`·`<N>m`·`<N>h`·`off`. The bootstrap calls it (`daily`); `ai-auth setup` runs it with `--if-missing` (an existing schedule is left alone) |
| `bin/new-worktree.sh <name>` | Creates worktree **always from an up-to-date `main`** |
| `bin/spec-init.sh [--check] [path]` | Wires **spec-kit** (Spec-Driven Development) into a project: scaffold, constitution seeded from ai-standards, gate hooks. See [ref/95-spec-kit.md](~/.config/ai-standards/ref/95-spec-kit.md) |
| `bin/bootstrap.sh` | Complete initial installation (includes scheduling) |
| `bin/provision-remote.sh [--gitops] <user@host> [scale]` | Puts a remote machine on the standard: by default through the relay (saved relay login → `ai-auth setup` → schedule); `--gitops`: read-only deploy token + credential + clone + bootstrap |

### Keeping other machines updated
Run from a machine that already has the relay login saved (`ai-auth install`, e.g.: the Mac):
```bash
bin/provision-remote.sh owner@host daily
```
Copies the relay login to the remote (0600, over the ssh stdin), runs `ai-auth setup --yes` there and
schedules `update.sh`. From then on the remote updates **without ssh and without Gitea**: the timer runs
`ai-auth setup --update`, which refreshes every bundle (ai-standards, dotfiles-scripts…), tool and step
of `setup/manifest` through the relay. ssh is used only for this first run.

`--gitops` keeps the older path for a remote that reaches Gitea: dedicated **read-only** deploy token,
the remote pulls from Gitea. Prerequisites: repo at `~/.config/ai-standards`, resolve
`git.example.com` (`/etc/hosts`) and trust the Gitea CA — see
[docs/runbook-new-machine.md](~/.config/ai-standards/docs/runbook-new-machine.md).

> The `bootstrap` **schedules `update.sh` automatically** on every machine — **launchd** on macOS, a **systemd `--user` timer** on Linux (cron when there is no systemd; the timer needs `loginctl enable-linger` to run without a session), **Scheduled Task** on Windows. Default: **`daily`** (3 AM). Configurable:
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
| Grok CLI | symlink `~/.grok/AGENTS.md` | ✅ |
| Kimi CLI | symlink `~/.kimi-code/AGENTS.md` | ✅ |
| Qwen Code | `@import` in `~/.qwen/QWEN.md` | ✅ |
| ZCode | managed block in `~/.zcode/AGENTS.md` | ✅ |
| Kilo | `instructions[]` in `kilo.jsonc` | ✅ |
| pi | `instructions` in `~/.pi/agent/settings.json` | ✅ |
| Cursor | generated `~/.cursor/rules/ai-standards.mdc` (`alwaysApply`) | ✅ |
| Crush | `context_paths` (best-effort) | ⚠️ |
| GitHub Copilot CLI | `@import` in `~/.copilot/copilot-instructions.md` | ⚠️ |
| Antigravity (`agy`) | plugin `~/.gemini/config/plugins/ai-standards/` + `skills.json` + statusline | ✅ |
| cagent | store-based; no simple instruction file | 📄 manual |

> **Windows:** `bin/sync-agents.ps1` wires instruction pointers, managed skills (directory junctions, no admin
> needed), Claude/pi/opencode subagents (needs a real Python), the Claude statusline (run through Git Bash) and the
> `guard-hook-bypass` PreToolUse hook (Claude, Codex, Gemini). Not ported: RTK, pi extensions, Cursor/Grok/Kimi/Qwen
> statuslines, plugins and `codex-agents`. `bootstrap.ps1` is still partial. Test: `powershell -File tests\test-sync-windows.ps1`.

## Machines

- **macbookpro** (macOS) — main development machine.
- **homeserver** (`203.0.113.100`, Linux, user `owner`) — homeserver with agents integrated with ai-memory.
- **CachyOS desktop x570** — same flow; see
  [docs/runbook-new-machine.md](~/.config/ai-standards/docs/runbook-new-machine.md).

Same source, same `bootstrap.sh`. Scripts are portable (`$HOME`, OS detection) and only touch the agents present on each machine.
