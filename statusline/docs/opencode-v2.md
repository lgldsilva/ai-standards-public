# OpenCode v2 CLI

OpenCode v2 supports TUI plugins with footer slots. When `~/.config/opencode/cli.json` exists, sync links this repository's local plugin package into `~/.config/opencode/plugins/ai-standards-statusline/`. Its `package.json` exports the CLI entrypoint at `./tui` (`tui.tsx`, using the OpenTUI Solid JSX runtime) alongside the server entrypoint. The plugin adds the cache countdown, plan usage, the selected model's price and the Caveman mode to `prompt.footer.status`, for example `cache 4m02  ⏳ 5h 23% ↻2h13 · sem 41% ↻5d4h  💰 $12.34  🏷 $0.30/$1.20  🗿 [CAVEMAN]`.

The renderer uses the documented CLI plugin APIs for location, model selection and catalog, session messages, theme, and footer slots. See [OpenCode CLI plugins](https://opencode.ai/v2/docs/cli/plugins/), [building CLI plugins](https://opencode.ai/v2/docs/build/plugins/cli/), and the [session schema](https://dev.opencode.ai/v2/docs/api/session/v2-session-get/). The plugin API is v2-specific and currently beta; V1 installations are left untouched. Session input/output token totals are cumulative, not the active context-window budget, so the renderer does not present them as context occupancy.

The countdown is computed in the plugin from the last assistant message and the provider: Anthropic is 5 minutes, or 1 hour when `ENABLE_PROMPT_CACHING_1H`, `CLAUDE_CODE_PROMPT_CACHE_TTL=1h`, or `AI_STATUSLINE_CACHE_TTL` says so. OpenAI GPT-5.6 and GPT-6 show a 30 minute floor (`cache ≥12m00`). Gemini and xAI are omitted. The same idle-compact policy as pi calls `client.session.compact` once per warm window while the session status is idle and the inbox is empty. It is on unless `AI_STATUSLINE_IDLE_COMPACT=0`.

## Layout

OpenCode already shows the model in the prompt and `directory:branch`, context tokens and session cost in this same footer row, so the plugin does not repeat them. The segment uses the shell renderer's emoji and colours: usage windows green, amber or red by pace, reset times and separators muted, balance mint and Caveman amber, all taken from the theme. It avoids glyphs that many fonts lack: `🪨` became `🗿` and there is no `⎇` or Nerd Font icon. It stays on one line. The plugin sets the host's footer row to `flexWrap: wrap` (with `rowGap: 0`), and `placeFooter()` in `footer-format.ts` picks the placement. If every segment fits after `directory:branch` and the shortcuts, it stays inline, in its compact form if needed (usage without reset times). Otherwise the box takes the full row width, so it always wraps onto its own line and `directory:branch` keeps the first line untruncated, with the shortcuts on the line below. On that line, segments that still do not fit are dropped from the lowest priority (cache, usage, balance, price, Caveman), never cut mid-word. The natural location width is computed like the host's label (`~/dir:branch`), because the host's box truncates itself to whatever width it gets. Test with `node --test footer-format.test.ts`.

## Model price

The footer shows the selected model's list price (`🏷 $0.30/$1.20`, USD per 1M input/output tokens, as in pi). `tui.tsx` takes the untiered `cost` entry of the selected model from `context.data.location.model.list()`, the host's model catalog, so it needs no network call and suits OpenCode Go's dollar-based quotas. Free models and models without cost data show no segment. Formatting lives in the pure `price-format.ts` (2 decimals, up to 3 below $0.10); test with `node --test price-format.test.ts`.

## Subscription models

OpenCode lists models reached through a subscription login with an empty cost. One example is `openai` through ChatGPT/Codex OAuth. For those models neither the price nor OpenCode's own `spent` shows. The plugin then falls back to the public models.dev list price from OpenCode's cache (`~/.cache/opencode/models.json`, re-read when it changes, checked at most once a minute). The price is marked as estimated (`🏷 ≈$2.00/$10.00`). It also shows the session's API-equivalent cost (`💵 ≈$0.42`), summed from each assistant message's tokens:
- input, output plus reasoning (billed as output, as OpenCode does), cache read and cache write, each at its own rate;
- context-tier rates once the prompt exceeds the tier size.

`≈` marks what the usage would cost on the API, not what the subscription bills. When the host does report a session cost, its own footer shows it and the estimate is hidden. The pure helpers are in `catalog-price.ts`; test with `node --test catalog-price.test.ts`.

## Usage segment

The footer also shows plan usage (`⏳ 5h 23% ↻2h13 · sem 41%`, `💰 $12.34`; each percentage is the consumed share of its window, coloured by pace, and `↻` is the time left until it resets) for the current model's provider. `usage-source.ts` resolves the provider id through `statusline/usage/ai-usage resolve` (provider from the selected model, `baseURL` from `opencode.json`, and only the auth type from `auth.json`, never the secrets) and reads `ai-usage get <id> --json` asynchronously with a 2 s timeout, on model/provider change and every 60 s; render only reads the cached result. Formatting lives in the pure `usage-format.ts` (same rules as `usage/lib/render.sh`, `~` suffix when stale); test with `node --test usage-format.test.ts`.
