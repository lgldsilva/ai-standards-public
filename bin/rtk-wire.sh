#!/usr/bin/env bash
# rtk-wire.sh — wires rtk's command-rewrite hook into every installed agent
# harness (ref/20-tokens.md), hook only, no RTK.md. Idempotent: run after
# installing or upgrading rtk (`ai-auth setup` does, as a manifest step).
#   Claude Code   always (its config may exist before the CLI)
#   Gemini, Cursor, Pi, OpenCode   only when their CLI is installed
#   Codex         `rtk init --codex` refuses --hook-only and writes the RTK.md
#                 import sync-agents.sh removes, so `rtk hook codex` goes into
#                 ~/.codex/hooks.json as a Bash PreToolUse entry instead (trust
#                 it once in Codex's /hooks)
# Exit 1 when any wiring failed; the others still run.
set -uo pipefail

command -v rtk >/dev/null 2>&1 || { echo "· rtk ausente — nada a ligar"; exit 0; }
rc=0

wire() { # $1=CLI names (a|b), "-" for always; $2=label; rest=extra rtk init flags
  local clis=$1 label=$2 c found=""
  shift 2
  if [ "$clis" != - ]; then
    for c in ${clis//|/ }; do command -v "$c" >/dev/null 2>&1 && found=1 && break; done
    [ -n "$found" ] || { echo "· $label ausente — pulado"; return 0; }
  fi
  if rtk init -g --hook-only --auto-patch "$@" >/dev/null 2>&1 </dev/null; then
    echo "✓ rtk → $label"
  else
    echo "! rtk init para $label falhou"; rc=1
  fi
}

codex_hook() { # adds `rtk hook codex` to ~/.codex/hooks.json once
  command -v codex >/dev/null 2>&1 || { echo "· codex ausente — pulado"; return 0; }
  local py="" p
  # a runnable interpreter: on Windows `python3` is often a Microsoft Store
  # stub that `command -v` finds but cannot run
  for p in python3 python; do
    command -v "$p" >/dev/null 2>&1 && "$p" -c "" >/dev/null 2>&1 && py=$p && break
  done
  [ -n "$py" ] || { echo "! codex: sem python3 para editar hooks.json"; rc=1; return 0; }
  mkdir -p "$HOME/.codex"
  if "$py" - "$HOME/.codex/hooks.json" <<'PY'
import json, os, sys
path = sys.argv[1]
data = {}
if os.path.exists(path) and os.path.getsize(path) > 0:
    with open(path) as f:
        data = json.load(f)
pre = data.setdefault("hooks", {}).setdefault("PreToolUse", [])
if not any(h.get("command") == "rtk hook codex" for e in pre for h in e.get("hooks", [])):
    pre.append({"matcher": "Bash", "hooks": [{"type": "command", "command": "rtk hook codex", "timeout": 10}]})
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, path)
PY
  then echo "✓ rtk → codex (hooks.json)"
  else echo "! codex: hooks.json ilegível — não alterado"; rc=1
  fi
}

agy_hook() { # adds `rtk hook antigravity` to ~/.gemini/config/hooks.json once (rtk init ignores --hook-only)
  command -v agy >/dev/null 2>&1 || { echo "· agy ausente — pulado"; return 0; }
  command -v python3 >/dev/null 2>&1 || { echo "! agy: sem python3 para editar hooks.json"; rc=1; return 0; }
  mkdir -p "$HOME/.gemini/config"
  if python3 - "$HOME/.gemini/config/hooks.json" <<'PY'
import json, os, sys
path = sys.argv[1]
data = {}
if os.path.exists(path) and os.path.getsize(path) > 0:
    with open(path) as f:
        data = json.load(f)
want = {"PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "rtk hook antigravity", "timeout": 10}]}]}
if data.get("rtk") != want:
    data["rtk"] = want
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, path)
PY
  then echo "✓ rtk → agy (hooks.json)"
  else echo "! agy: hooks.json ilegível — não alterado"; rc=1
  fi
}

wire -                         claude
wire gemini                    gemini   --gemini
wire "cursor-agent|cursor"     cursor   --agent cursor
wire pi                        pi       --agent pi
wire opencode                  opencode --opencode
codex_hook
agy_hook
exit "$rc"
