# Status lines

`bin/sync-agents.sh` distributes the shared renderer and wires each harness only through its documented status-line interface. Edit this source tree, then run `ai-standards update`; do not edit generated copies.

## Implementations

| Implementation | Harnesses | Fields |
|---|---|---|
| `statusline-command.sh` | Claude Code, Antigravity CLI, Copilot CLI, Grok CLI, Kimi Code, pi, Qwen Code | Directory, branch, model, context usage and token counts when supplied, USD cost when supplied, Caveman badge, optional cache TTL |
| `statusline-cursor.sh` | Cursor CLI | Cursor model/worktree fields, directory, branch, context and USD cost when supplied, optional cache TTL |
| Native footer | Gemini CLI | Gemini-provided model and context percentage |
| Native item list | Codex CLI | Current directory, Git branch, model/reasoning, context used/remaining percentages, context-window size |
| `statusline/opencode/` plugin | OpenCode v2 CLI | Directory, branch, selected model and its USD price per 1M tokens when known, session USD cost when available, Caveman badge, optional cache TTL |
| Usage limits (`statusline/usage/ai-usage`) | Claude Code, Antigravity CLI, Copilot CLI, Grok CLI, Kimi Code, pi, Qwen Code, Cursor CLI, OpenCode v2 CLI | Consumed share of each quota window (`⏳ 5h 23% ↻2h13 · sem 41%`) and remaining balance (`💰 $12.34`) from the harness payload or a cached provider adapter; empty when no provider resolves |

Provider usage limits, per-harness sources, provider endpoints, cache, and limitations: [statusline/docs/usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).

No renderer invents unavailable data. Cache TTL means configured prompt-cache lifetime, not a live countdown. Claude Code's documented `prompt_cache.ttl` payload field is displayed directly; command renderers also accept `AI_STATUSLINE_CACHE_TTL` when inherited (positive number plus `s`, `m`, `h`, or `d`, for example `5m` or `1h`). Claude Code's `CLAUDE_CODE_PROMPT_CACHE_TTL=5m|1h`, `ENABLE_PROMPT_CACHING_1H=1`, and `FORCE_PROMPT_CACHING_5M=1` are also recognized. Provider cache-token counts do not reveal expiry.

## Harness documentation

Each supported harness has its own setup and data-source notes:

| Harness | Documentation |
|---|---|
| Claude Code | [statusline/docs/claude-code.md](~/.config/ai-standards/statusline/docs/claude-code.md) |
| Gemini CLI | [statusline/docs/gemini-cli.md](~/.config/ai-standards/statusline/docs/gemini-cli.md) |
| Antigravity CLI | [statusline/docs/antigravity-cli.md](~/.config/ai-standards/statusline/docs/antigravity-cli.md) |
| Copilot CLI | [statusline/docs/copilot-cli.md](~/.config/ai-standards/statusline/docs/copilot-cli.md) |
| Grok CLI | [statusline/docs/grok-cli.md](~/.config/ai-standards/statusline/docs/grok-cli.md) |
| Kimi Code | [statusline/docs/kimi-code.md](~/.config/ai-standards/statusline/docs/kimi-code.md) |
| pi | [statusline/docs/pi.md](~/.config/ai-standards/statusline/docs/pi.md) |
| Cursor CLI | [statusline/docs/cursor-cli.md](~/.config/ai-standards/statusline/docs/cursor-cli.md) |
| Codex CLI | [statusline/docs/codex.md](~/.config/ai-standards/statusline/docs/codex.md) |
| Qwen Code | [statusline/docs/qwen-code.md](~/.config/ai-standards/statusline/docs/qwen-code.md) |
| OpenCode v2 CLI | [statusline/docs/opencode-v2.md](~/.config/ai-standards/statusline/docs/opencode-v2.md) |

Crush, Kilo and ZCode are not included because their current official documentation does not define a supported custom status-line interface.

## Wiring and limits

- JSON command hooks preserve explicit user settings, including Qwen's native preset and custom command modes. Gemini's old managed command is removed in favor of its native footer, and its context percentage is enabled only when the preference is unset.
- Grok and Kimi TOML wiring preserves unrelated tables. Codex gets a native item list only when `tui.status_line` is absent; user lists are retained. Codex inline or dotted `tui` definitions, multiline strings/arrays, escaped keys, and array-of-table configs are left untouched when the line editor cannot safely distinguish their syntax; configure those manually.
- OpenCode v2's plugin is linked only when `~/.config/opencode/cli.json` exists. OpenCode v1 remains untouched.
- Cursor's command is still activated through Cursor's UI; sync only installs its renderer.
- Kimi consumes the first output line and applies a 300 ms budget. Qwen allows up to 5 seconds and at most two rows; both scripts keep their output compact.
- Git probes use `--no-optional-locks` in the shared command renderer to avoid competing with an agent's index updates.
