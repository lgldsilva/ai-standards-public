# 20 — RTK (optional)

> Optional: if `command -v rtk` finds nothing, use normal commands. No script or rule in
> this repository depends on it, and agents need nothing from this page: the hook is transparent.

---

## RTK (Rust Token Killer)

Token-saving CLI proxy (60–90% on dev operations). Open-source project:
**https://github.com/rtk-ai/rtk** (install from there; follow the project's README).
On a new machine `ai-auth setup` installs it (release binary into `~/.local/bin`, no root;
`tool rtk` in `setup/manifest`) and runs `bin/rtk-wire.sh`, which applies the wiring below
to every harness installed on the machine.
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

### Wiring per harness (hook only, no `RTK.md`)
Run on each machine after installing or upgrading RTK: `~/.config/ai-standards/bin/rtk-wire.sh`
does all of it, idempotent, skipping harnesses that are not installed. Do not invoke
`rtk <cmd>` manually. What it runs:

```bash
rtk init -g --hook-only --auto-patch              # Claude Code
rtk init -g --hook-only --auto-patch --gemini
rtk init -g --hook-only --auto-patch --agent cursor
rtk init -g --hook-only --auto-patch --agent pi
rtk init -g --hook-only --auto-patch --opencode
```

Codex: `rtk init --codex` refuses `--hook-only` and writes the `RTK.md` import that
`sync-agents.sh` removes, so add `rtk hook codex` to `~/.codex/hooks.json` as a `PreToolUse`
entry with matcher `Bash`, and mark the hook as trusted in `/hooks`.

Antigravity (`agy`): `rtk init --agent antigravity` ignores `--hook-only` and writes a
`plugins/rtk/rules/AGENTS.md` file, so `bin/rtk-wire.sh` adds `rtk hook antigravity`
directly to `~/.gemini/config/hooks.json` under `rtk.PreToolUse` with matcher `run_command`.
