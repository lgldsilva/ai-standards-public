# Antigravity CLI

Antigravity CLI supports a custom command status line. Sync deploys `statusline-command.sh` under `~/.gemini/antigravity-cli/` and wires the CLI's `settings.json`, preserving a foreign command.

The renderer uses the documented JSON fields for model, workspace directory, context window and usage, and USD cost when supplied. Branch and dirty state come from the payload's `vcs` object when present (no `git` subprocess); otherwise a single `--no-optional-locks` probe supplies them. Stdin is read with a deadline (`AI_STATUSLINE_INPUT_TIMEOUT`, default 2s) so a held-open pipe exits cleanly instead of being killed. The setup and payload contract are documented in [Antigravity CLI statusline](https://www.antigravity.google/docs/cli/statusline/).

A countdown appears only when the payload includes `prompt_cache.expires_at`. Gemini's implicit cache has no guaranteed TTL, so none is invented. `AI_STATUSLINE_CACHE_TTL` still shows a configured duration. Antigravity has no `/compact` command; `/context` and `/rewind` are the documented context controls.

Usage limits: the segment reads the payload's `quota` buckets (remaining fraction and reset time) and never reads or shows the account email. No network request is made. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
