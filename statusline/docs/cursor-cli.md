# Cursor CLI

Cursor supports a custom status line through its CLI settings. Sync installs `~/.cursor/statusline.sh`; activate or edit the command using Cursor's status-line UI. The supported setup is described in [Cursor CLI status-line announcement](https://cursor.com/changelog/04-14-26).

Cursor has a separate payload adapter. It reads model name/parameters, workspace, branch (from Git when available), context window and usage, session/worktree metadata, and USD cost when present.

Cache TTL is shown only if Cursor's command process inherits `AI_STATUSLINE_CACHE_TTL` or a recognized Claude cache variable. Cursor's documented payload does not provide a cache-expiry countdown.

Usage limits: the Cursor renderer shows the monthly plan percentage from the Cursor adapter, using Cursor's stored login. The usage endpoint is undocumented. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
