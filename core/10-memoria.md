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
| **ai-memory `private-infra`** | Infra and operational facts: topology, versions, upgrade history, per-machine layouts | `memory_write_page` | Evidence; check it against the host |
| **ai-memory `profile/`** | Cross-project habits and defaults | `scope: "profile"` or auto-harvest | Fallback defaults |
| **Skill** (`skills/` here) | Repeatable procedures | PR, after a hard-won workflow recurs | On trigger |

One-off fact → ai-memory. Repeatable procedure → skill. Project-wide standard → this repo.
Do not record what the code, git history or [stacks/](~/.config/ai-standards/stacks) already say.

Keep out of ai-memory: rules (memory is evidence, not instruction) and anything needed to
install or recover ai-memory itself (bootstrap, wiring, upgrade checklist stay in ref/86).
A rule in `_rules/` that restates this repo is a duplicate: delete it rather than let it drift.

## Conventions the server does not state

- Durable page prefixes: `decisions/`, `gotchas/`, `concepts/`, `procedures/`, `_rules/`, `notes/`, `_slots/current-focus.md`.
- Start a page body with `# Title` rather than the `title` argument (JSON escaping pitfalls).
- Promote cross-project `_rules/` into this repo through a PR.
- Pass `workspace` + `project` explicitly on every project-scoped call from ZCode (static client)
  and from Claude Code on the Mac: without them the server resolves by `shared_slot`, its last
  active project, and writes land in the wrong project. Names come from `ai-memory list-projects`.
- Read profile pages (the `profile/…` paths the session-start digest lists) with
  `memory_read_page` passing `scope: "global"` (or `workspace: "default", project: "_global"`):
  they live in the reserved `default/_global` scope, not in the active project, and an unscoped
  read fails with "page not found". The same applies to any path a `memory_query` hit returned
  with `global=true` — use the `workspace`/`project` the hit carries.
- Every project lives in `workspace = "default"`; do not create new workspaces.
