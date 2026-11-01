# 20 — RTK (optional)

> Optional: if `command -v rtk` finds nothing, use normal commands. No script or rule in
> this repository depends on it, and agents need nothing from this page: the hook is transparent.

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
