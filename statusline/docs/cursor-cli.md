# Cursor CLI

Cursor supports a custom status line through its CLI settings. Sync installs `~/.cursor/statusline.sh`; activate or edit the command using Cursor's status-line UI. The supported setup is described in [Cursor CLI status-line announcement](https://cursor.com/changelog/04-14-26).

Cursor has a separate payload adapter. It reads model name/parameters, workspace, branch (from Git when available), context window and usage, session/worktree metadata, and USD cost when present.

The renderer shows a countdown when `prompt_cache.expires_at` is present, and `prompt_cache.ttl` or `AI_STATUSLINE_CACHE_TTL` as a duration otherwise. Cursor's documented payload does not include that expiry, and `updateIntervalMs` only debounces updates, so the line does not tick while idle. Context compaction from outside the session is `/summarize` (alias `/compress`); the status-line script cannot send it.

Usage limits: the Cursor renderer shows the monthly plan percentage from the Cursor adapter, using Cursor's stored login. The usage endpoint is undocumented. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
