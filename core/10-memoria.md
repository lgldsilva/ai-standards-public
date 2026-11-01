# 10 — Persistent Memory (ai-memory)

The MCP server **ai-memory** at `https://aimemory.example.com` is the long-term
memory for every agent CLI on the owner's machines. Hooks capture sessions, so do not write
routine notes by hand. Tool routing is injected by the server at session start and is not
repeated here. Install, CLI, hooks, markers, LLM health:
[ref/86-ai-memory-ops.md](~/.config/ai-standards/ref/86-ai-memory-ops.md).

## Where knowledge goes

| Layer | Holds | How it changes | Precedence |
|---|---|---|---|
| **ai-standards** (this repo) | Normative rules for every project | Commit + PR only | Highest |
| **ai-memory `decisions/`** | Project architecture decisions | `memory_write_page` | High, for that project |
| **ai-memory `profile/`** | Cross-project habits and defaults | `scope: "profile"` or auto-harvest | Fallback defaults |
| **Skill** (`skills/` here) | Repeatable procedures | PR, after a hard-won workflow recurs | On trigger |

One-off fact → ai-memory. Repeatable procedure → skill. Project-wide standard → this repo.
Do not record what the code, git history or [stacks/](~/.config/ai-standards/stacks) already say.

## Conventions the server does not state

- Durable page prefixes: `decisions/`, `gotchas/`, `concepts/`, `procedures/`, `_rules/`, `notes/`, `_slots/current-focus.md`.
- Start a page body with `# Title` rather than the `title` argument (JSON escaping pitfalls).
- Promote cross-project `_rules/` into this repo through a PR.
- ZCode is a static MCP client: pass `workspace` + `project` explicitly, from the nearest `.ai-memory.toml`.
