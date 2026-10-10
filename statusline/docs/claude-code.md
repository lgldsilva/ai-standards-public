# Claude Code

Claude Code supports a command-backed status line. `sync-agents.sh` installs `statusline-command.sh` at `~/.claude/statusline-command.sh` and wires `~/.claude/settings.json` when no foreign command is configured.

The command receives a JSON snapshot on stdin. This renderer reads `workspace.current_dir`, `workspace`/git branch hints, `model.display_name` or `model.id`, `context_window.context_window_size`, `used_percentage`, `current_usage`, and `cost.total_cost_usd`. The documented input and configuration format are in [Claude Code: Customize your status line](https://code.claude.com/docs/en/statusline).

The status-line JSON includes `prompt_cache.ttl` (for example `5m` or `1h`), which the renderer displays directly. Claude Code also documents `CLAUDE_CODE_PROMPT_CACHE_TTL=5m|1h`; `ENABLE_PROMPT_CACHING_1H=1` and `FORCE_PROMPT_CACHING_5M=1` are recognized when inherited by the status-line process. `AI_STATUSLINE_CACHE_TTL=...` is a general override. This is the configured inactivity lifetime, not a countdown; see [Claude Code status-line prompt-cache fields](https://code.claude.com/docs/en/statusline#prompt-cache-fields), [Claude Code environment variables](https://code.claude.com/docs/en/env-vars), and [Anthropic prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching).

Usage limits: the segment (`⏳ 5h … · sem …`) reads the payload's `rate_limits` when present (Pro/Max subscriptions). Without it, the Claude adapter uses Claude Code's own credentials. An `ANTHROPIC_BASE_URL` that points at a known provider switches to that provider's adapter. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
