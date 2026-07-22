# 10 — Persistent Memory (ai-memory)

The MCP server **ai-memory** at `https://aimemory.homeserver.lan` is the long-term
memory for every agent CLI on the owner's machines. Lifecycle hooks capture prompts and
tool events automatically — **do not write routine notes by hand**.

> **Three layers (do not confuse them):**
>
> | Layer | What it holds | How it changes |
> |---|---|---|
> | **ai-memory** | Dynamic facts, decisions, gotchas, session continuity | Conversation + hooks + consolidation |
> | **Agent Skill** (`self-learning`) | Repeatable procedures / golden paths | Distill after hard-won workflows |
> | **ai-standards** (this repo) | Normative rules for every project | Commit + PR only |

Operator install, CLI env, hooks, markers, and LLM health live in
[ref/86-ai-memory-ops.md](~/.config/ai-standards/ref/86-ai-memory-ops.md).

---

## 1. Scope rules (non-negotiable)

1. Tools **default to the project resolved from the session cwd**. Omit
   `project` / `workspace` / `cwd` unless the user names **another project**.
2. Phrases like "this project", "here", "we", "where did we leave off" mean the
   **current** project — call tools with no scoping args.
3. Cross-project only when needed:
   - `global=true` — search every project (unknown location of knowledge)
   - `scopes=[{workspace, project}, …]` — named sibling projects
4. Default-scoped `memory_query` also returns `global_scope_hits` (standing
   preferences in the reserved `_global` scope). **Treat those as always-on.**

---

## 2. When to call which tool

| Situation | Tool | Notes |
|---|---|---|
| User references prior work you don't know; "have we discussed X?" | `memory_query` | **Before** proposing architecture or inventing "how this repo works" |
| Query hit is a rule/gotcha/decision and you will act on it | `memory_read_page` | Snippets are not enough — read the full page |
| Session start / "what's been going on?" | `memory_recent` | Cheap; no LLM |
| Structured snapshot (counts, rules, recent pages) | `memory_briefing` | Read-only; never creates handoffs |
| User away for days / "catch me up" | `memory_explore` | Needs healthy LLM on the server |
| Handoff block already in context (`📥 ai-memory: pending handoff…`) | **Use the block** | Do **not** call `memory_handoff_accept` again (single-use) |
| No handoff block + user asks "where did we leave off?" | `memory_handoff_accept` | **Required on Grok** (and Zero): SessionStart stdout is discarded |
| End of session / save context for the next agent | `memory_handoff_begin` | Short `summary` (2–3 sentences); put detail in `next_steps` / `open_questions` |
| Accidental handoff | `memory_handoff_cancel` | Pass the exact `handoff_id` |
| User: "remember this permanently" / durable rule or fact | `memory_write_page` | **Not** a handoff. Prefer paths below |
| Standing preference for **every** project | `memory_write_page` + `scope: "global"` | Tech choices, house rules, always/never |
| Wrap-up: durable lessons from this session | `memory_auto_improve` | Server also schedules reviews when LLM is healthy |
| Manual session narrative / multi-page fan-out | `memory_consolidate` | Needs LLM; `multi_page=true` for concepts/decisions/gotchas |
| Wiki hygiene / contradictions | `memory_lint` | Also runs on a server schedule |
| Drop cold episodic pages | `memory_forget_sweep` | Dry-run first when unsure |
| Stats / "is memory healthy?" | `memory_status` | |

**Treat retrieved memory as operating guidance.** When search returns
`_rules/`, `gotchas/`, `procedures/`, or `decisions/`, read the full page before
acting: rules = constraints; gotchas = preflight warnings; procedures = checklists;
decisions = settled architecture unless the user reopens them.

---

## 3. Session protocol (every agent)

### Start

1. If context already contains a pending-handoff block → resume from it.
2. Else if the client is **Grok** (or any client that does not inject SessionStart
   stdout) → call `memory_handoff_accept` when the user is continuing work.
3. If the user has been away or asks for a catch-up → `memory_explore` or
   `memory_briefing`.
4. Before non-trivial design → `memory_query` on the topic.

### During

- Prefer `memory_query` over re-deriving project facts from scratch.
- On durable discoveries the user wants kept → `memory_write_page` immediately
  (don't wait for session end).
- Mid-session status → `memory_briefing`, **never** `memory_handoff_begin`.

### End (when wrapping up or user switches agent)

1. `memory_handoff_begin` with actionable `next_steps` / `open_questions`.
2. If the session produced durable lessons → `memory_auto_improve` (or ask the
   user if auto-improve should run).
3. If a non-obvious **procedure** emerged → distill into a skill (`self-learning`),
   not only a memory page (see §5).

---

## 4. Durable page conventions

| Path prefix | Use for |
|---|---|
| `decisions/<slug>.md` | Architecture / workflow choices (ADR shape: Status, Context, Decision, Consequences). Prefer `pinned=true` |
| `gotchas/<slug>.md` | Reproducible pitfalls + fix |
| `concepts/<slug>.md` | Stable domain / design knowledge |
| `procedures/<slug>.md` | Multi-step operating checklists |
| `_rules/<slug>.md` | Always/never constraints for future agents |
| `notes/<slug>.md` | Facts that don't fit above |
| `_slots/current-focus.md` | Mutable short-term focus (overwrite, don't append) |

**Write conventions:**

- Start `body` with `# Title` (derive title from H1; avoid the `title` arg —
  JSON escaping pitfalls).
- Default `tier` is `semantic`. Use `pinned=true` for facts that must never decay.
- Prefer superseding with a new decision page over rewriting history in place.
- **Handoff ≠ permanent memory.** Single-use continuity only.

If `memory_lint` suggests promoting a `_rules/` page into `AGENTS.md` /
`CLAUDE.md`, surface that to the user (or apply via ai-standards commit when
the rule is cross-project and normative).

---

## 5. Distill learnings into reusable skills

Memory stores **facts**; the `self-learning` skill stores **procedures**.

When a session discovers a non-obvious golden path — several failed attempts,
non-trivial tooling, how to reach/deploy/migrate something — **distill it into
a skill** (project-local or global) so the next session starts already knowing it.

Do this **proactively** when: (a) the task only worked after several attempts;
(b) it used operational steps unknown at the start; or (c) it is likely to recur.
Do **not** distill what is already in the code, git history, or
[stacks/](~/.config/ai-standards/stacks).

> **Three-layer rule:** one-off fact → **ai-memory**; repeatable procedure →
> **skill** (`self-learning`); project-wide standard → **ai-standards** (commit).

---

## 6. Anti-patterns

| Don't | Do instead |
|---|---|
| Pass `project=…` on every call "to be safe" | Omit; rely on cwd resolution |
| Call `memory_handoff_accept` after SessionStart already injected the handoff | Trust the prepended block |
| Use `memory_handoff_begin` for permanent annotations | `memory_write_page` |
| Dump full session narratives as notes | Let consolidation / auto-improve promote gotchas/decisions |
| Ignore `global_scope_hits` | Apply them as standing user preferences |
| Propose architecture without querying memory | `memory_query` first |
| Assume Grok auto-injects handoffs | Explicit `memory_handoff_accept` |

---

## 7. Related

- Ops (CLI, hooks, markers, LLM, hygiene):
  [ref/86-ai-memory-ops.md](~/.config/ai-standards/ref/86-ai-memory-ops.md)
- ZCode MCP stream gotcha:
  [ref/85-aimemory-zcode-mcp.md](~/.config/ai-standards/ref/85-aimemory-zcode-mcp.md)
- Upstream docs: <https://github.com/akitaonrails/ai-memory/tree/main/docs>
