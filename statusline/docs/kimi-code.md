# Kimi Code

Kimi Code uses `[status_line].command` in `~/.kimi-code/tui.toml`. Sync wires the shared renderer when the config exists and preserves a foreign command.

The renderer supports Kimi's flat snapshot: `model` (string), `cwd`, `gitBranch`, `contextUsage` (0–1), `contextTokens`, and `maxContextTokens`. Kimi renders the first output line and enforces a 300 ms command budget; see [Kimi Code configuration files](https://moonshotai.github.io/kimi-code/en/configuration/config-files.html).

Kimi's documented status-line snapshot does not provide cache TTL. `AI_STATUSLINE_CACHE_TTL` is displayed only if the Kimi process inherits it; do not use cache-hit token counts as an expiry estimate.

Usage limits: not shown yet. The Kimi adapter is pending because its usage endpoint did not validate with the available credentials, so the segment stays empty. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
