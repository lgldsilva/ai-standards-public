# statusline/ — managed status lines

**Status line** scripts distributed by `bin/sync-agents.sh` to each agent
present on the machine. They are the **single source**: never edit the generated copies
(`~/.claude/statusline-command.sh`, `~/.grok/...`, `~/.cursor/statusline.sh`, …) —
edit here, commit and run `ai-standards update` (or `sync-agents.sh`).

## Files

| Script | Agents | Schema |
|---|---|---|
| `statusline-command.sh` | Claude Code, Gemini CLI, Antigravity CLI, Copilot CLI, Grok CLI, Kimi Code, pi | Normalizes each payload (see below) — [Claude doc](https://code.claude.com/docs/en/statusline.md) |
| `statusline-cursor.sh` | Cursor CLI | Cursor's own schema (`.model.param_summary`, `.model.max_mode`, `.autorun`, `.vim.mode`) |

`statusline-command.sh` shows directory (with `~`), git branch (+`*` if dirty), model,
caveman badge (when active in that harness dir), colored context bar
(green/amber/red), used/total/remaining tokens and session cost.
`statusline-cursor.sh` is more compact and uses Cursor's own fields.

## Harness coverage

| Harness | Hook | Wiring (done by sync) | Payload |
|---|---|---|---|
| Claude Code | `statusLine` command | `~/.claude/settings.json` | Claude schema (reference) |
| Gemini CLI / Antigravity | `statusLine` command | `settings.json` of each | Claude schema |
| Copilot CLI | `statusLine` command | `~/.copilot/settings.json` | Claude schema; `display_name` may be null → falls back to `model.id`; cost is premium requests, not USD |
| Grok CLI | `[ui.status_line] type="command"` | `~/.grok/config.toml` | Claude-like + `context_window.context_tokens`, `workspace.branch` |
| Kimi Code | `[status_line] command` | `~/.kimi-code/tui.toml` | **Flat**: `model` (string), `cwd`, `gitBranch`, `contextUsage` (0–1), `contextTokens`, `maxContextTokens`. Uses only the **1st line** and kills the command after **300 ms** |
| pi | extension footer API (no command setting) | `pi-extensions/statusline` (symlinked by sync) + script in `~/.pi/agent/` | Claude-shaped payload built by the extension |
| Cursor CLI | `statusLine` in `cli-config.json` | manual/UI (script delivered by sync) | Cursor schema → `statusline-cursor.sh` |
| Codex | `[tui] status_line` = built-in item list only | — | no custom command → not covered |
| OpenCode, Kilo, Crush | none | — | not covered |

## How sync distributes

`sync-agents.sh` (idempotent, only touches what exists):

1. **`deploy_script`** copies the script to each agent's path, comparing
   **content** with `cmp -s` (no false drift). Creates rolling `.ais-bak` backup
   on replacement.
2. **`wire_json_statusline`** ensures `.statusLine` in `settings.json`
   (Claude/Gemini/Antigravity/Copilot) via `jq`.
3. **`wire_toml_statusline`** ensures the status-line table in TOML configs
   (Grok `[ui.status_line]`, Kimi `[status_line]`); the rest of the file is kept.
4. Both wirers **never overwrite a custom foreign status line**: they only
   (re)wire if absent or if the command already points at `statusline-command.sh`.
5. **Cursor**: wiring lives in `~/.cursor/cli-config.json` — done manually/UI;
   sync only delivers the script.

## Resolved gotchas

- **Locale**: under `LC_NUMERIC=pt_BR.UTF-8`, `printf "%.Nf"`/`awk` break with
  JSON decimal point numbers (expect comma) → empty bar (`00%`) and cost
  `$0,00`. `statusline-command.sh` forces `export LC_NUMERIC=C` (only that category,
  to preserve UTF-8 for Nerd Font glyphs). The Cursor one avoids the problem using
  `jq … floor` instead of `printf`.
- **Tilde**: `${cwd/#$home/\~}` injects literal `\~` that `echo -e` does not convert →
  resolved with `case` and literal `~`.
- **git index.lock**: the status line runs constantly; a plain `git status` may
  refresh the index and take `index.lock`, racing the agent's own `git commit`.
  The script uses `git --no-optional-locks` and a single
  `status --porcelain=v2 --branch` call (branch + dirty in one process — also
  keeps it well inside Kimi's 300 ms budget).
- **Bad payload**: invalid JSON / missing `jq` degrades to a minimal line instead of
  aborting on `set -u`.
