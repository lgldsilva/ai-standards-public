# Grok CLI

Grok CLI uses `[ui.status_line]` in `~/.grok/config.toml`. Sync deploys the shared renderer and preserves a foreign status-line command.

The renderer accepts the Claude-like model/workspace fields plus `context_window.context_tokens` and `workspace.branch`. The official hook, snapshot, and TOML shape are documented in [Grok CLI status line](https://docs.x.ai/build/features/status-line).

No cache TTL is inferred from token usage. Set `AI_STATUSLINE_CACHE_TTL` in the environment launching Grok only when the configured provider TTL is known; the displayed value is a duration, not time remaining.

Usage limits: Grok CLI maps to the xAI adapter, which is pending validation and not yet shipped. Until it is, the segment stays empty. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
