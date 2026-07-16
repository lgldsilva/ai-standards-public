# 20 — Token Economy Tools (optional)

> ⚠️ **ALL OPTIONAL / CONDITIONAL.** These are external tools that **may or may not be
> installed** on each machine. Treat each as an *enhancement*: if the command does not exist
> on this machine, **ignore the corresponding section** and use normal commands.
> **No script or rule in this repository depends on them.**
>
> Check for their presence before using: `command -v rtk` · `command -v caveman`.

---

## RTK (Rust Token Killer)

Token-saving CLI proxy (60–90% on dev operations). Open-source project:
**https://github.com/rtk-ai/rtk** (install from there; follow the project's README).
⚠️ **Windows support uncertain** — may work only on macOS/Linux. If it doesn't install on
Windows, simply operate without it.

When available, common commands are automatically rewritten by the agent hook
(e.g., `git status` → `rtk git status`), with **0 tokens of overhead** — transparent.

### Meta-commands (use `rtk` directly)
```bash
rtk gain              # Token savings analytics
rtk gain --history    # Usage history with savings
rtk discover          # Missed opportunities in agent history
rtk proxy <cmd>       # Run raw command without filtering (debug)
```

### Verification
```bash
command -v rtk && rtk --version    # if absent, ignore RTK on this machine
rtk gain                            # should work (not "command not found")
```
⚠️ **Name collision:** if `rtk gain` fails, it could be `reachingforthejack/rtk`
(Rust Type Kit) installed instead.

### Usage via hook
When installed, common commands are rewritten by the Claude Code hook
(`rtk hook claude` in `PreToolUse`/`Bash`). Do not invoke `rtk <cmd>` manually.

---

## caveman

Compresses the agent's **output** tokens by ~65% by making it "talk like a caveman"
(fragments, no filler words, substance over verbosity) — without losing
technical accuracy. Open-source: **https://github.com/juliusbrussee/caveman** · requires Node ≥ 18.
Integrates with Claude Code, Codex, Gemini, Cursor and +30 agents via slash commands.
✅ Supports **Windows, macOS and Linux** (dedicated installers).

### Installation
```bash
# macOS / Linux / WSL / Git Bash
curl -fsSL https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.sh | bash
# Windows (PowerShell 5.1+)
irm https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.ps1 | iex
```

### Commands (agent slash commands)
| Command | What it does |
|---|---|
| `/caveman [lite\|full\|ultra\|wenyan]` | Activates compression at the chosen level |
| `/caveman-commit` | Generates a terse conventional commit (≤ 50 chars) |
| `/caveman-review` | One-line PR comments with specific fix suggestions |
| `/caveman-stats` | Session token usage + accumulated savings |
| `/caveman-compress <file>` | Rewrites a memory file in "caveman-speak" |

> Optional. If not installed on this machine, the `/caveman*` slash commands won't
> exist — just operate normally.
