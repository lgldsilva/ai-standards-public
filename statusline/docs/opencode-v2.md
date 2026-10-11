# OpenCode v2 CLI

OpenCode v2 supports TUI plugins with footer slots. When `~/.config/opencode/cli.json` exists, sync links this repository's local plugin package into `~/.config/opencode/plugins/ai-standards-statusline/`. Its `package.json` exports the CLI entrypoint at `./tui` (`tui.tsx`, using the OpenTUI Solid JSX runtime) alongside the server entrypoint. The plugin adds directory, branch, selected model, session USD cost when available, Caveman badge, and configured cache TTL to `prompt.footer.status`.

The renderer uses the documented CLI plugin APIs for location/VCS data, model selection, cached session cost, and footer slots. See [OpenCode CLI plugins](https://opencode.ai/v2/docs/cli/plugins/), [building CLI plugins](https://opencode.ai/v2/docs/build/plugins/cli/), and the [session schema](https://dev.opencode.ai/v2/docs/api/session/v2-session-get/). The plugin API is v2-specific and currently beta; V1 installations are left untouched. Session input/output token totals are cumulative, not the active context-window budget, so the renderer does not present them as context occupancy.

The countdown is computed in the plugin from the last assistant message and the provider: Anthropic is 5 minutes, or 1 hour when `ENABLE_PROMPT_CACHING_1H`, `CLAUDE_CODE_PROMPT_CACHE_TTL=1h`, or `AI_STATUSLINE_CACHE_TTL` says so. OpenAI GPT-5.6 and GPT-6 show a 30 minute floor (`cache ≥12m00`). Gemini and xAI are omitted. The same idle-compact switch as pi (`AI_STATUSLINE_IDLE_COMPACT=1`, plus `AI_STATUSLINE_IDLE_COMPACT_AFTER`, `AI_STATUSLINE_CACHE_COMPACT_MARGIN`, and `AI_STATUSLINE_IDLE_COMPACT_MIN_TOKENS`) calls `client.session.compact` once per warm window while the session status is idle and the inbox is empty.

## Model price

The footer shows the selected model's list price right after the model name (`🤖 minimax-m3  |  🏷 $0.30/$1.20`, USD per 1M input/output tokens). `tui.tsx` takes the untiered `cost` entry of the selected model from `context.data.location.model.list()`, the host's model catalog, so it needs no network call and suits OpenCode Go's dollar-based quotas. Free models and models without cost data show no segment. Formatting lives in the pure `price-format.ts` (2 decimals, up to 3 below $0.10); test with `node --test price-format.test.ts`.

## Usage segment

The footer also shows plan usage (`⏳ 5h 23% ↻2h13 · sem 41%`, `💰 $12.34`; each percentage is the consumed share of its window) for the current model's provider. `usage-source.ts` resolves the provider id through `statusline/usage/ai-usage resolve` (provider from the selected model, `baseURL` from `opencode.json`, and only the auth type from `auth.json`, never the secrets) and reads `ai-usage get <id> --json` asynchronously with a 2 s timeout, on model/provider change and every 60 s; render only reads the cached result. Formatting lives in the pure `usage-format.ts` (same rules as `usage/lib/render.sh`, `~` suffix when stale); test with `node --test usage-format.test.ts`.
