# GitHub Copilot CLI

Copilot CLI supports a command status line in `~/.copilot/settings.json`. Sync installs the shared renderer and wires `statusLine` only when the current command is absent or already managed.

The renderer reads the Claude-shaped snapshot fields for model, workspace, context window and usage. It displays cost only if the payload includes `cost.total_cost_usd`; Copilot premium-request counts are not converted into money. See [Copilot CLI configuration reference](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference).

Cache TTL is shown only when the command receives an explicit TTL field or inherits `AI_STATUSLINE_CACHE_TTL` / a recognized Claude cache variable. The status line cannot infer provider cache expiry from cache-token counters.

Usage limits: sync sets `footer.showQuota` to `true` only when the key is absent, so the premium-request quota appears in Copilot's footer. The shared segment also shows the monthly window from the Copilot adapter. Accounts on token-based billing have no premium quota and show nothing. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
