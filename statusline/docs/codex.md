# Codex CLI

Codex CLI has a native item picker in `[tui].status_line` rather than a custom command hook. Sync adds `current-dir`, `git-branch`, `model-with-reasoning`, `context-used`, `context-remaining`, and `context-window-size` to `~/.codex/config.toml` only when the user has no explicit list.

To avoid rewriting complex TOML, sync leaves inline/dotted `tui` definitions, multiline strings/arrays, escaped keys, array-of-table configurations, and invalid TOML untouched. Add `status_line` manually in those files.

The native footer provides those built-in values; it does not accept the shared formatter or expose a custom cache-TTL item. See the official [Codex configuration reference](https://developers.openai.com/codex/config-reference) and the [native status-line item definitions](https://github.com/openai/codex/blob/main/codex-rs/tui/src/bottom_pane/status_line_setup.rs). The UI reports context percentages and the context-window size; session-cumulative token counters are not substituted for current context occupancy, and this configuration does not claim USD cost. OpenAI's prompt-cache floor is not shown here. `/compact` is manual; `codex queue` enqueues a message and does not compact.

Usage limits: sync adds Codex's native `five-hour-limit` and `weekly-limit` items to `[tui].status_line`, only when the list is absent or still the previous managed default. Codex draws them itself, so the shared segment is not used here. See [usage-limits.md](~/.config/ai-standards/statusline/docs/usage-limits.md).
