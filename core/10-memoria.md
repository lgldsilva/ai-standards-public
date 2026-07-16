# 10 — Persistent Memory

The MCP server `ai-memory` at `https://aimemory.homeserver.lan` captures prompts and tool
calls automatically. **Do not write routine notes by hand** — the hooks already do that.

**Usage:** `memory_query` to search previous knowledge, `memory_recent` to resume,
`memory_write_page` when the user asks to save a lasting fact,
`memory_handoff_accept` for "where we left off" (SessionStart already consumes it automatically).

> Tools anchor to the current directory's project. **Do not** pass `project`/`workspace`
> unless the user mentions **another project by name**.
>
> **Distinction:** ai-memory = accumulated dynamic knowledge; ai-standards = static
> normative standards (change by commit, not by conversation).

## Distill learnings into reusable skills

Memory stores **facts**; the `self-learning` skill (Claude Code) stores **procedures**.
When a session discovers a non-obvious "golden path" — a workflow that took several
attempts, non-trivial tooling, or how to reach/deploy/migrate something — **distill it
into a skill** (project-local or global) so the next session already starts knowing it.

Do this **proactively**, without waiting for the user to ask, when: (a) the task only
worked after several attempts; (b) it used operational steps you didn't know at the
start; or (c) it is likely to recur. Do not distill what is already in the code, in the
git history, or in an appendix of [stacks/](~/.config/ai-standards/stacks).

> **Three-layer rule:** one-off fact → **ai-memory**; repeatable procedure →
> **skill** (self-learning); project-wide standard → **ai-standards** (commit).
