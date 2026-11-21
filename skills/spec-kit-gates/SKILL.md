---
name: spec-kit-gates
description: Run the ai-standards gates at a spec-kit phase boundary — invoked by .specify hooks before /speckit.plan, /speckit.tasks and /speckit.implement, or directly, to check whether a spec-driven change is ready to advance.
---

# spec-kit gates (ai-standards)

Bridges GitHub **spec-kit** and the ai-standards rules: spec-kit adds phases, it
removes no gate. Invoked by `.specify/extensions.yml`, installed by
`~/.config/ai-standards/bin/spec-init.sh`.

**Argument** (`$ARGUMENTS`): `plan` | `tasks` | `implement`. Empty ⇒ infer from
the repository state (see §4). Anything else ⇒ run all three.

Normative background: [ref/95-spec-kit.md](~/.config/ai-standards/ref/95-spec-kit.md).

---

## 1. `plan` — before proposing architecture

Runs before `/speckit.plan`. Advisory (`optional: true`): report and let the user decide.

1. **ai-memory first.** `memory_query` on the feature topic. If it returns pages
   under `decisions/`, `_rules/` or `gotchas/`, read them in full with
   `memory_read_page` — a settled decision is not reopened without the user
   saying so ([core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md)).
2. **Search the code first.** Use grep/ripgrep and read the relevant files to see
   how the codebase already solves the problem (principle 7; semidx is archived).
3. **Stack appendix.** Check whether `stacks/{java,go,react}.md` applies; the
   concrete build/test commands live there.

Report as: what memory already decided · what already exists in the code · what
is genuinely new. If step 1 contradicts the spec, say so **before** planning.

## 2. `tasks` — before breaking work down

Runs before `/speckit.tasks`. Advisory.

The task list is a plan, and per
[core/80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §6 plans that
**outlive the session** live as **issues on the project forge**, not only in local files (a
plan fully delivered in the same session is exempt). If the feature spans
sessions, confirm (or create) one issue in the project's repository, body in
markdown, linking the spec path.

```bash
# Forge-host example (adjust to your instance; the gitea-pr skill resolves
# credentials the same way via git credential fill):
FORGE_HOST=<your-gitea-host>
GT=$(printf "host=$FORGE_HOST\nprotocol=https\n" \
     | git credential fill | sed -n 's/^password=//p')
curl -s -X POST "https://$FORGE_HOST/api/v1/repos/<owner>/<REPO>/issues" \
  -H "Authorization: token $GT" -H "Content-Type: application/json" \
  -d "$PAYLOAD"
```

Full flow (PR, CI, merge): the `gitea-pr` skill.

Also: `tasks.md` uses the honest 3-level status — `✅ tested`, `⚡ implemented`,
`📐 sketch` (§80.5). Never mark a stub as done.

## 3. `implement` — before writing code

Runs before `/speckit.implement`. **Mandatory** (`optional: false`) — execute it,
do not just print it.

```bash
# 1. Not on main, and the base is up to date
git rev-parse --abbrev-ref HEAD                 # must NOT be main/master
git fetch origin && git rev-list --count HEAD..origin/main   # expect 0

# 2. Gates that the stack can run right now
~/.config/ai-standards/scripts/validate.sh      # detects the stack
```

Then check, and state the result plainly:

| Check | Rule |
|---|---|
| Every bug in scope has a **failing** test first | [50-testes.md](~/.config/ai-standards/core/50-testes.md) — no red, no proof |
| `plan.md` describes behavior, not line-by-line code | [ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md) |
| Review will come from someone who did not implement | §80.3 + pedido protocol ([ref/pedido.md](~/.config/ai-standards/ref/pedido.md)) — fresh subagent, then human, self-review only as declared last resort |
| Coverage floor ≥ 90% is achievable for the touched packages | [50-testes.md](~/.config/ai-standards/core/50-testes.md) |

If a gate fails: **fix the cause or stop and ask**. Never set
`AI_STANDARDS_SKIP` — that requires explicit human authorization in the current
session ([30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §7).

## 4. Inferring the phase

With no argument, pick the earliest phase whose artifact is still missing for the
active feature under `specs/`:

| State | Phase |
|---|---|
| `spec.md` exists, `plan.md` does not | `plan` |
| `plan.md` exists, `tasks.md` does not | `tasks` |
| `tasks.md` exists | `implement` |
| no `specs/` directory | report that this is not a spec-kit project and stop |

## 5. When SDD itself is the wrong tool

If the change is a bug fix, a 1–2 file edit, a mechanical refactor or a throwaway
prototype, say so: the SDD cycle is heavier than the change deserves, and
over-engineering is a smell
([40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md)). The ordinary
flow plus the usual gates is the correct answer there.
