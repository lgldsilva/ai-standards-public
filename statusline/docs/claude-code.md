# Claude Code

Claude Code supports a command-backed status line. `sync-agents.sh` installs `statusline-command.sh` at `~/.claude/statusline-command.sh` and wires `~/.claude/settings.json` when no foreign command is configured.

The command receives a JSON snapshot on stdin. This renderer reads `workspace.current_dir`, `workspace`/git branch hints, `model.display_name` or `model.id`, `context_window.context_window_size`, `used_percentage`, `current_usage`, and `cost.total_cost_usd`. The documented input and configuration format are in [Claude Code: Customize your status line](https://code.claude.com/docs/en/statusline).

The status-line JSON includes `prompt_cache.expires_at` (epoch seconds), `warm`, and `ttl` (`5m` or `1h`). When `expires_at` is set the renderer shows the remaining time (`cache 4m02`) or `cache cold`. `ttl` alone, `CLAUDE_CODE_PROMPT_CACHE_TTL=5m|1h`, `ENABLE_PROMPT_CACHING_1H=1`, `FORCE_PROMPT_CACHING_5M=1`, and `AI_STATUSLINE_CACHE_TTL` are still a configured duration, not a countdown. See [Claude Code status-line prompt-cache fields](https://code.claude.com/docs/en/statusline#prompt-cache-fields), [Claude Code environment variables](https://code.claude.com/docs/en/env-vars), and [Anthropic prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching).

Sync sets `statusLine.refreshInterval` to 15 when the command is the managed script and the field is absent, so Claude redraws the countdown during idle. There is no idle hook that can run `/compact`. For pauses longer than five minutes, set `promptCacheTtl` or `CLAUDE_CODE_PROMPT_CACHE_TTL=1h` (a more expensive cache write, a one-hour window). That default is not changed here.

Usage limits: the segment (`⏳ 5h … · sem …`) reads the payload's `rate_limits` when present (Pro/Max subscriptions). Without it, the Claude adapter uses Claude Code's own credentials. An `ANTHROPIC_BASE_URL` that points at a known provider switches to that provider's adapter. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).

Layout: Claude Code sets `COLUMNS` before running the command and draws every output line. When the status line is wider than the terminal, the renderer prints two lines: directory, branch and model, then context, cost, cache and usage. See the width-aware layout notes in [statusline/README.md](~/.config/ai-standards/statusline/README.md).
