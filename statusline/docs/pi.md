# pi

pi's status line is an extension API, not a shell command setting. Sync links `pi-extensions/statusline` into `~/.pi/agent/extensions/` and installs the shared renderer at `~/.pi/agent/statusline-command.sh`.

The extension builds a Claude-shaped snapshot from pi's model, context usage, workspace and session cost, then forwards it to the common renderer. The supported extension UI and context APIs are documented in [pi extensions](https://pi.dev/docs/latest/extensions).

The displayed cache TTL comes from `AI_STATUSLINE_CACHE_TTL` or recognized Claude cache variables inherited by pi. pi does not provide a universal cache-expiry timestamp.

Usage limits: the extension passes pi's active route (provider, base URL, and OAuth or API-key auth) to the shared segment, and forwards rate-limit response headers to `ai-usage ingest`, which keeps the cache fresh without extra requests. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
