# pi

pi's status line is an extension API, not a shell command setting. Sync links `pi-extensions/statusline` into `~/.pi/agent/extensions/` and installs the shared renderer at `~/.pi/agent/statusline-command.sh`.

The extension builds a Claude-shaped snapshot from pi's model, context usage, workspace and session cost, then forwards it to the common renderer. The supported extension UI and context APIs are documented in [pi extensions](https://pi.dev/docs/latest/extensions).

When the active model has `promptCache`, the extension computes `expires_at` from the last assistant message and that tier (`PI_CACHE_RETENTION=long` selects `long`; an Anthropic `cacheWrite1h` uses the 1h tier). The footer appends a live `cache 4m02` label every second without re-running the script. OpenAI routes are a floor (`cache ≥12m00`). Models without `promptCache` show no countdown. The shared script is told `prompt_cache.display=extension` so it does not print a second copy.

While the TUI is idle (`ctx.isIdle()`, no pending messages), the extension calls `ctx.compact()` once per warm window after `AI_STATUSLINE_IDLE_COMPACT_AFTER` seconds (default 180), when at most `AI_STATUSLINE_CACHE_COMPACT_MARGIN` seconds remain (default 45) and context is at least `AI_STATUSLINE_IDLE_COMPACT_MIN_TOKENS` (default 8000). That runs unless `AI_STATUSLINE_IDLE_COMPACT=0`. The compact still has to start before the deadline: once the window is cold, compacting would resend the full transcript. The native cache warmer is left on its current setting.

Model price: on session start and model change the extension sets the `ai-standards-price` status (`🏷 $1.40/$4.40`, USD per 1M input/output tokens from `ctx.model.cost`) with `ctx.ui.setStatus()`, so it appears on the second footer line with other extension statuses. The status is cleared for models without cost data or with both rates at zero. The formatter is `price-format.ts` next to `index.ts`, with the same decimal rules as `statusline/opencode/price-format.ts`; test with `node --test price-format.test.ts` in `pi-extensions/statusline`.

Usage limits: the extension passes pi's active route (provider, base URL, and OAuth or API-key auth) to the shared segment, and forwards rate-limit response headers to `ai-usage ingest`, which keeps the cache fresh without extra requests. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).

Layout: the extension passes the footer width to the script as `AI_STATUSLINE_COLUMNS`, minus 14 columns for the cache countdown it appends, and keeps up to two script lines. When a long path or branch does not fit, the script returns where you are (directory, branch, model) on the first line and the metrics on the second. A terminal resize re-runs the script. Extension statuses such as the price follow on the next line. The pure helpers are in `script-lines.ts`; test with `node --test script-lines.test.ts`.
