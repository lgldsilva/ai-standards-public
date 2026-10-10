# Qwen Code

Qwen Code supports command mode under `ui.statusLine` in `~/.qwen/settings.json`. Sync deploys the shared renderer and wires that nested key without replacing a foreign command.

The renderer reads `model.display_name`, `workspace.current_dir`, `git.branch`, context-window size/usage/current tokens, and `cost.total_cost_usd` when present. The schema, sample command and timeout behavior are documented in [Qwen Code status line](https://qwenlm.github.io/qwen-code-docs/en/users/features/status-line/).

Cache TTL is not part of Qwen's documented input schema. It can be shown when the Qwen process inherits `AI_STATUSLINE_CACHE_TTL`; cached-token totals do not establish how long entries remain valid.
