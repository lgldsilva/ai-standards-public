# statusline/ — managed status lines

**Status line** scripts distributed by `bin/sync-agents.sh` to each agent
present on the machine. They are the **single source**: never edit the generated copies
(`~/.claude/statusline-command.sh`, `~/.gemini/...`, `~/.cursor/statusline.sh`) —
edit here, commit and run `ai-standards update` (or `sync-agents.sh`).

## Files

| Script | Agents | Schema |
|---|---|---|
| `statusline-command.sh` | Claude Code, Gemini CLI, Antigravity CLI | Claude Code statusLine schema (`.context_window.used_percentage`, `.cost.total_cost_usd`, …) — [doc](https://code.claude.com/docs/en/statusline.md) |
| `statusline-cursor.sh` | Cursor CLI | Cursor's own schema (`.model.param_summary`, `.model.max_mode`, `.autorun`, `.vim.mode`) |

`statusline-command.sh` shows directory (with `~`), git branch, model, colored
context bar (green/amber/red), used/total/remaining tokens and session cost.
`statusline-cursor.sh` is more compact and uses Cursor's own fields.

## How sync distributes

`sync-agents.sh` (idempotent, only touches what exists):

1. **`deploy_script`** copies the script to each agent's path, comparing
   **content** with `cmp -s` (no false drift). Creates rolling `.ais-bak` backup
   on replacement.
2. **`wire_json_statusline`** ensures `.statusLine` in `settings.json`
   (Claude/Gemini/Antigravity) via `jq` — does **not** overwrite a custom
   foreign statusLine (only (re)wires if absent or if it was already a `statusline-command.sh`).
3. **Cursor**: wiring lives in `~/.cursor/cli-config.json` (`Shell(...)`) — done
   manually/UI; sync only delivers the script.

## Resolved gotchas

- **Locale**: under `LC_NUMERIC=pt_BR.UTF-8`, `printf "%.Nf"`/`awk` break with
  JSON decimal point numbers (expect comma) → empty bar (`00%`) and cost
  `$0,00`. `statusline-command.sh` forces `export LC_NUMERIC=C` (only that category,
  to preserve UTF-8 for Nerd Font glyphs). The Cursor one avoids the problem using
  `jq … floor` instead of `printf`.
- **Tilde**: `${cwd/#$home/\~}` injects literal `\~` that `echo -e` does not convert →
  resolved with `case` and literal `~`.
