# Grok CLI

Grok CLI uses `[ui.status_line]` in `~/.grok/config.toml`. Sync deploys the shared renderer and preserves a foreign status-line command.

The renderer accepts the Claude-like model/workspace fields plus `context_window.context_tokens` and `workspace.branch`. The official hook, snapshot, and TOML shape are documented in [Grok CLI status line](https://docs.x.ai/build/features/status-line).

xAI does not publish a prompt-cache TTL, and the status-line payload has cache token counts but no `expires_at`. The renderer does not invent a countdown. `refresh_interval` can redraw the line while idle, and it is left unset. `/compact` stays manual; nothing in the CLI compacts an idle session from the status-line script.

Usage limits: Grok CLI maps to the xAI adapter. It reads the Grok CLI OAuth token from `~/.grok/auth.json` (`GROK_HOME`), read only, and shows the SuperGrok weekly window as `sem`. When billing is unavailable, it falls back to the management-API balance, which needs `XAI_MANAGEMENT_KEY` and `XAI_TEAM_ID`. The billing endpoint is undocumented and reverse-engineered. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
