# Pedido protocol — request-to-plan with blind review loops

Every request — new feature, incremental piece, or minimal adjustment — becomes a
**pedido** (a request brief) before implementation. The format comes from the
[uno-com-escada](https://github.com/viktorkav/uno-com-escada) request files: a dense
brief with ordered priorities, hard restrictions, measurable targets, and the
definition of done written **before** any code. Conflicts between known
options are resolved by priority order, not by questions.

**Scope.** A "request" is a user instruction that changes artifacts (code, docs,
config, infrastructure). Requests that are purely read-only — questions, one-off
analysis, exploration with no pending work — skip the plan and the gates; if the
analysis produces pending work, that work becomes a request (and a tracked
issue on the project's forge,
[core/80-ia-coding.md §6](~/.config/ai-standards/core/80-ia-coding.md)).
Subagent tasks dispatched under a parent request inherit the parent's pedido and
do not open their own.

**Missing information is not resolved by priorities.** Priorities settle
conflicts between known options. When the request lacks a needed fact (target
environment, audience, constraint), the plan records the gap in §8 as an
explicit assumption to confirm — or the agent stops and asks the user before
the plan gate runs. Priorities never invent facts.

The protocol has three parts:

1. **The plan** — the pedido template, answered in the plan (below).
2. **Two review gates** — plan gate and delivery gate.
3. **The blind review loop** — how each gate runs until it ends with zero critiques.

Applies to simple sessions and orchestrated sessions alike. Deepwork
([ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md)) is the multi-phase
specialization; this page is the always-on baseline.

## 1. The plan (pedido template)

Answer these sections in the plan, before implementation. All sections are always
present; a minimal adjustment answers them in one or two lines each.

1. **Objective** — one dense paragraph: what to build, for whom, and what
   "works" means in concrete terms.
2. **Priorities** — numbered, **ordered**, for when things conflict. Conflict is
   resolved by the order, not by asking.
3. **Restrictions / non-goals** — hard rules and what the change must NOT touch
   ("the rest stays as is").
4. **Target / context** — environment and measurable numbers where they exist
   (latency, size, cost, before/after deltas). For noisy shared environments,
   compare before/after on the same conditions instead of chasing absolute values.
5. **Scope** — the "what" enumerated at fine granularity; anything not listed is
   out of scope.
6. **Verification** — at least two verifications, each with method and measurable
   criterion. Not a visual request? Verification is still behavioral and
   measurable: automated test per interface touchpoint, regression suite stays
   green, before/after measurement, report of measured numbers. When severity
   matters, grade it: **grave** (blocks delivery), **médio** (fix before merge),
   **menor** (note only). Iterate until nothing above "menor". This grading
   governs **verification findings** only; the review loop (§3) counts critiques
   of **every** severity and ends only at zero.
7. **Done when (pronto quando)** — tied to the verifications plus an explicit
   deliverables list (artifacts, reports, docs to update).
8. **Environment / assumptions (ambiente)** — tool paths, where work products
   go, etiquette (close only what you opened; don't kill processes you didn't
   start), and any gap in the request recorded as an explicit assumption to
   confirm.

## 2. The two review gates

Every request passes two gates, and **both use the same blind review loop** (§3):

- **Plan gate** — before the first line of implementation, the plan is reviewed
  by a **fresh subagent** that receives **only the plan** — no session context,
  no code, no author explanations. The reviewer may read repository files to
  check feasibility, but the review target is the plan; the implementer's
  reasoning never reaches it. The original user request is part of the plan's
  §1 objective, so the reviewer can detect a plan unfaithful to the request.
  Run the reviewer in **plan-only mode** (no project-structure preamble): for
  `oracle`, ask for the review of the plan text only; any structural context
  the reviewer needs must live in the plan itself.
- **Delivery gate** — each phase/delivery is reviewed by a **fresh subagent**
  that receives **only the artifacts**: the diff, the verification outputs (test
  results, measurements, reports), and the acceptance criteria. It may read the
  repository to run tests and trace the diff; it never receives the
  implementer's reasoning, summaries, or justifications.

## 3. The blind review loop

The review gates run as a loop, modeled on the visual critic of the original
pedido ("a fresh subagent each round that sees only the renders, never the code
or the reasoning"):

1. **A fresh subagent every round.** No reviewer sees prior rounds, prior
   critiques, or the author's explanations — a fresh eye re-reads the whole
   artifact each round.
2. **A critique is resolved by changing the artifact**, not by arguing with the
   reviewer. If a critique comes from ambiguity, the fix is making the artifact
   unambiguous.
3. **The loop ends only when a fresh round returns zero critiques.** A zeroed
   round does not count if it was not the last one; the zeroed round must be the
   final one.
4. **Fixes must not regress the artifact**: each fresh round re-evaluates the
   whole artifact, not just the delta.
5. **Round cap**: a gate runs at most **5 fresh rounds**. If round 5 is not
   zeroed, the gate is unresolved — stop and report to the user (see §3a), it is
   not satisfied.
6. **Escalation guard**: if the same point returns as a critique for 2
   consecutive fresh rounds, stop and escalate to the user instead of iterating
   forever. Escalation aborts the loop and does **not** satisfy the gate.
7. **Fallback when a fresh subagent is not available**: the review order is
   subagent → human → self-review. A **human** reviewer who did not write the
   artifact counts as an independent round and satisfies the gate on a zeroed
   round (the human is fresh by nature; the same human may run consecutive
   rounds). Self-review is the last resort, only when no subagent and no human
   are available: it is declared as such, with the risks stated (see
   [core/80-ia-coding.md §3](~/.config/ai-standards/core/80-ia-coding.md)),
   does **not** satisfy the gate, and the session reports the review as not
   independently satisfied.

## 3a. Unresolved gate — what stays blocked

While a gate is unresolved (cap reached, escalated, or only self-reviewed):

- the corresponding work does **not** advance: no implementation on an unresolved
  plan gate, no merge/PR-approval on an unresolved delivery gate;
- the honest status ceiling is `⚡ implemented` — never `✅ tested`, which
  requires the delivery gate (see
  [core/80-ia-coding.md §4–5](~/.config/ai-standards/core/80-ia-coding.md));
- the user decides: change the artifact per the critiques, authorize a
  different reviewer, or accept the risk explicitly.

## 4. Three scales, same sections

| Scale | When | What changes |
|---|---|---|
| **Full pedido** | New feature or new project | All sections detailed; both gates run the full loop |
| **Incremental piece** | Adding to existing work | Plan opens with current state ("read before touching"); adds mandatory regression verification and before/after comparison; gates keep full loop |
| **Minimal adjustment** | Small fixes and tweaks | Numbered items with exact values; "the rest stays as is"; still runs both gates — the plan review simply ends at its first zeroed fresh round (§3.3 as usual) |

Read-only requests (questions, one-off analysis) skip the gates entirely (see
Scope above). For a read-only request that still deserves a plan — decided by
**size of pending impact**: the analysis will produce artifacts, changes, or
recommendations someone will act on (e.g. a long audit feeding a refactor) —
the report itself is the delivery: the delivery gate reviews the
**report + evidence** instead of a diff, and the same loop applies. Pure Q&A
and exploration with no actionable output never need a plan.

## 5. Worktree and branch by default

Every **new** request starts in a **new worktree** from an updated base (continuations stay on their branch, below)
([core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §1):
`ai-standards new-worktree <name>`.

Two standing exceptions keep ongoing work intact:

- **Continuing work**: if the request continues an existing unmerged branch
  (review fixes on an open PR, the incremental pieces of the same pedido),
  stay on that branch — the branch is already the isolated workspace. Fetch and
  rebase on the updated base first ([core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §2).
- **Own-folder exception**: working in the repo's existing folder requires the
  user to ask for it explicitly — and even then a **dedicated work branch** is
  mandatory: never work loose on the current checkout or on `main`.

The delivery gate reviews the delivery itself; the git side goes through the
normal workflow: work on the branch (§3 of
[core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md)),
Conventional Commits (§4), PR with green gates.
