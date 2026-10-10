# OpenCode v2 CLI

OpenCode v2 supports TUI plugins with footer slots. When `~/.config/opencode/cli.json` exists, sync links this repository's local plugin package into `~/.config/opencode/plugins/ai-standards-statusline/`. Its `package.json` exports the CLI entrypoint at `./tui` (`tui.tsx`, using the OpenTUI Solid JSX runtime) alongside the server entrypoint. The plugin adds directory, branch, selected model, session USD cost when available, Caveman badge, and configured cache TTL to `prompt.footer.status`.

The renderer uses the documented CLI plugin APIs for location/VCS data, model selection, cached session cost, and footer slots. See [OpenCode CLI plugins](https://opencode.ai/v2/docs/cli/plugins/), [building CLI plugins](https://opencode.ai/v2/docs/build/plugins/cli/), and the [session schema](https://dev.opencode.ai/v2/docs/api/session/v2-session-get/). The plugin API is v2-specific and currently beta; V1 installations are left untouched. Session input/output token totals are cumulative, not the active context-window budget, so the renderer does not present them as context occupancy. The API also exposes no cache-expiry countdown.

Cache TTL comes from `AI_STATUSLINE_CACHE_TTL` or the recognized Claude cache variables inherited by OpenCode. It represents configured duration, not time remaining.
