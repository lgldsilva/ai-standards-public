# pi

pi's status line is an extension API, not a shell command setting. Sync links `pi-extensions/statusline` into `~/.pi/agent/extensions/` and installs the shared renderer at `~/.pi/agent/statusline-command.sh`.

The extension builds a Claude-shaped snapshot from pi's model, context usage, workspace and session cost, then forwards it to the common renderer. The supported extension UI and context APIs are documented in [pi extensions](https://pi.dev/docs/latest/extensions).

The cache window restarts at the start of the last request that reached the provider (the assistant message timestamp; errored requests are skipped) or at pi's last cache-warming refresh. Its length is the model's `promptCache` tier when pi has one (`PI_CACHE_RETENTION=long` selects `long`; an Anthropic `cacheWrite1h` on the newest write uses the 1h tier), otherwise the shared provider table: OpenAI GPT-5.6 and later are a 30 minute floor (`cache ≥12m00`), and `AI_STATUSLINE_CACHE_TTL` sets any other duration. The footer appends a live `cache 4m02` label every second without re-running the script; models with no known lifetime show no countdown. The shared script is told `prompt_cache.display=extension` so it does not print a second copy.

## Idle compaction

pi's own `/compact` sends a separate request (its summarization prompt, the transcript flattened to text, caching off), so it costs full input price whenever it runs. The extension (`idle-compact.ts`) summarizes through a normal hidden turn instead: same system prompt, tools and history, so the provider serves the context from cache. The turn's answer becomes the compaction through `session_before_compact`; only that answer is kept.

It fires once per user input, when all of these hold:

- the TUI is idle with no queued messages, and nothing was typed for `AI_STATUSLINE_IDLE_COMPACT_AFTER` seconds (default 180);
- at most `AI_STATUSLINE_CACHE_COMPACT_MARGIN` seconds (default 45) of the cache window remain;
- the provider table allows it: `anthropic`, and `openai` with GPT-5.6 or later. Everything else is off (DeepSeek caches on disk for hours, older OpenAI models have no write premium, `openai-codex` bills by ChatGPT plan, others publish no lifetime). `AI_STATUSLINE_IDLE_COMPACT_PROVIDERS=anthropic,zai` replaces the table;
- the context is above `AI_STATUSLINE_IDLE_COMPACT_MIN_TOKENS` (default 8000) and above pi's `keepRecentTokens`, below which pi refuses to compact;
- the expected saving from the model's rates is positive: `p × context × max(cacheWrite, input)` avoided against `context × cacheRead + 2000 × output` spent, with `p = AI_STATUSLINE_IDLE_COMPACT_RETURN_P` (default 0.5), the chance the user resumes the session.

During the summary turn tool calls are blocked, and typing abandons it (the full context stays). A turn that ends with an error, an abort or no text does not compact. `AI_STATUSLINE_IDLE_COMPACT=0` turns the feature off. The native cache warmer keeps its own setting.

Measured on `openai/gpt-6-luna` with a 26k-token session: the summary turn read 25,088 tokens from cache and 854 uncached, wrote 514, and cost $0.0006, against about $0.003 for pi's default compaction or for a cold resume. The next turn sent 1.8k tokens and answered from the checkpoint.

Model price: on session start and model change the extension sets the `ai-standards-price` status (`🏷 $1.40/$4.40`, USD per 1M input/output tokens from `ctx.model.cost`) with `ctx.ui.setStatus()`, so it appears on the second footer line with other extension statuses. The status is cleared for models without cost data or with both rates at zero. The formatter is `price-format.ts` next to `index.ts`, with the same decimal rules as `statusline/opencode/price-format.ts`; test with `node --test price-format.test.ts` in `pi-extensions/statusline`.

Usage limits: the extension passes pi's active route (provider, base URL, and OAuth or API-key auth) to the shared segment, and forwards rate-limit response headers to `ai-usage ingest`, which keeps the cache fresh without extra requests. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).

Layout: the extension passes the footer width to the script as `AI_STATUSLINE_COLUMNS`, minus 14 columns for the cache countdown it appends, and keeps up to two script lines. When a long path or branch does not fit, the script returns where you are (directory, branch, model) on the first line and the metrics on the second. A terminal resize re-runs the script. Extension statuses such as the price follow on the next line. The pure helpers are in `script-lines.ts`; test with `node --test script-lines.test.ts`.
