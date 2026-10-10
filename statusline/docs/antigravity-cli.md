# Antigravity CLI

Antigravity CLI supports a custom command status line. Sync deploys `statusline-command.sh` under `~/.gemini/antigravity-cli/` and wires the CLI's `settings.json`, preserving a foreign command.

The renderer uses the documented JSON fields for model, workspace directory, context window and usage, and USD cost when supplied. The setup and payload contract are documented in [Antigravity CLI statusline](https://www.antigravity.google/docs/cli/statusline/).

Cache TTL appears only when supplied by the payload, inherited from Claude's cache variables, or set with `AI_STATUSLINE_CACHE_TTL` in the CLI environment. Otherwise no TTL is displayed.

Usage limits: the segment reads the payload's `quota` buckets (remaining fraction and reset time) and never reads or shows the account email. No network request is made. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
