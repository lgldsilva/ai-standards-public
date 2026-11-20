# Pedido protocol — request-to-plan with blind review loops

Every request — new feature, incremental piece, or minimal adjustment — becomes a
**pedido** (a request brief) before implementation. The format comes from the
[uno-com-escada](https://github.com/viktorkav/uno-com-escada) request files: a dense
brief with ordered priorities, hard restrictions, measurable targets, and the
definition of done written **before** any code. Ambiguity is resolved by priority
order, not by questions.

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
7. **Pronto quando (done when)** — tied to the verifications plus an explicit
   deliverables list (artifacts, reports, docs to update).
8. **Ambiente / assumptions** — tool paths, where work products go, and etiquette
   (close only what you opened; don't kill processes you didn't start).

## 2. The two review gates

Every request passes two gates, and **both use the same blind review loop** (§3):

- **Plan gate** — before the first line of implementation, the plan is reviewed
  by a **fresh subagent** (e.g. `oracle` or `reviewer` profile) that receives
  **only the plan** — no session context, no code, no author explanations.
- **Delivery gate** — each phase/delivery is reviewed by a **fresh subagent**
  that receives **only the artifacts**: the diff, the verification outputs (test
  results, measurements, reports), and the acceptance criteria. Never the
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
5. **Escalation guard**: if the same point returns as a critique for 2
   consecutive fresh rounds, stop and escalate to the user instead of iterating
   forever. Escalation aborts the loop and does **not** satisfy the gate.
6. **Fallback only when no subagent and no human are available**: the review
   order is subagent → human (a human round satisfies the gate like any
   independent round) → self-review, declared as such, with the risks stated
   (see [core/80-ia-coding.md §3](~/.config/ai-standards/core/80-ia-coding.md)).
   The gate is not waived by self-review; it is marked as not independently
   satisfied.

## 4. Three scales, same sections

| Scale | When | What changes |
|---|---|---|
| **Full pedido** | New feature or new project | All sections detailed; both gates run the full loop |
| **Incremental piece** | Adding to existing work | Plan opens with current state ("read before touching"); adds mandatory regression verification and before/after comparison; gates keep full loop |
| **Minimal adjustment** | Small fixes and tweaks | Numbered items with exact values; "the rest stays as is"; still runs both gates — plan review may end after a single fresh round **when it returns zero critiques**, delivery review still runs the full loop |

## 5. Worktree and branch by default

Every request starts in a **new worktree** from an updated base
([core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md) §1):
`ai-standards new-worktree <name>`.

Working **in the repo's own folder** is the exception and requires the user to
ask for it explicitly — and even then a **dedicated work branch** is mandatory:
never work loose on the current checkout or on `main`.

The delivery gate reviews the delivery itself; the git side goes through the
normal workflow: work on the branch (§3 of
[core/30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md)),
Conventional Commits (§4), PR with green gates.
