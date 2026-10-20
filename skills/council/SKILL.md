---
name: council
description: >-
  Use for decisions with real trade-offs and no obvious single answer —
  contested architecture calls, "which of these two approaches", claims worth
  stress-testing before committing — where a single oracle opinion risks
  anchoring on one framing. Not for routine implementation, trivial lookups,
  or decisions the user has already made. Runs independent parallel analyses
  plus an honest synthesis that preserves disagreement.
disable-model-invocation: true
---

# Council

Council is a workflow, not an agent. Asking one agent to "argue with itself" produces a single voice wearing different hats — it doesn't actually reduce blind spots. Council instead runs real independent analysis: several separately-scoped subagents examine the same question with no visibility into each other's reasoning, and the orchestrating session (you) synthesizes their verdicts honestly, including where they disagree.

Do not reach for this for routine work — see `model-routing` for the normal single-agent decision table. Council is for the minority of decisions where being wrong is expensive and a second (and third) independent read is worth the cost: irreversible migration, security or data-integrity decision, distributed concurrency risk, cross-system architecture change, or unresolved disagreement after ordinary investigation.

## When to use

- A genuine architecture fork with real trade-offs on both sides, not a preference call.
- A claim you (or the user) are about to act on that deserves stress-testing before it becomes code.
- Cases where you notice you're anchored on one framing and want an unbiased second pass.
- The user explicitly asks for multiple opinions before deciding.

## Process

1. **Frame the question precisely.** State the decision, the options on the table, and what's actually at stake if it's wrong. A vague prompt produces vague, unusable verdicts from every panelist.
2. **Launch the panel in parallel, in one message.** Spawn fresh subagents from the ai-standards roster (`~/.config/ai-standards/agents/`, synced to every harness) — never a fork or context-inheriting clone, which would inherit your context and anchor on your framing, defeating the point. Pick panelists whose *vantage point* genuinely differs, not just their label:
   - `oracle` — design/trade-off lens, forward-looking.
   - `reviewer` — risk/failure-mode lens; point it at the concrete plan or diff text as if reviewing it.
   - `librarian` (when the question turns on external prior art) or `explorer` (when it turns on codebase evidence) — an independent research pass with no framing hints beyond the raw question, to catch what the other two might both miss.
   Give each one the *same* neutral question. Do not tell any panelist what another one might say.
3. **Wait for every panelist to finish.** Reconcile missing or failed lanes honestly — do not silently paper over a panelist that never returned.
4. **Do not average silently.** Read each verdict as evidence, not a vote. Note explicitly: where they agree, where they diverge, and what evidence each one offers for its position.
5. **Synthesize as yourself.** Give a final recommendation and say why — which evidence tipped it. If a panelist raised a real risk that didn't win, say so anyway; a minority report that gets silently dropped is the exact failure mode this workflow exists to avoid. If implementation risk remains material after synthesis, route the chosen plan through `oracle` once more before executing.
6. **Present dissent, not just the answer.** The user should be able to see what was disputed and by whom, not just a single merged conclusion.

## Output shape

```
Recommendation: <one clear call>

Agreement: <what all panelists converged on>

Dissent:
- oracle: <verdict, key reason>
- reviewer: <verdict, key reason>
- librarian/explorer: <verdict, key reason>

Why this recommendation: <the evidence that tipped it, and what risk from the dissent, if any, still stands unresolved>
```

## Anti-patterns

- Asking one agent to produce three "perspectives" in a single response. That's role-play, not independent analysis — skip it.
- Using a fork or context-inheriting clone as a panelist. It shares your context and will converge on your framing.
- Collapsing disagreement into a bland "there are trade-offs both ways" — if you ran council, you owe the user an actual call.
- Running this for decisions that aren't actually contested — it's expensive; reserve it.
- Letting panelists write code or edit files: council is read-only analysis; implementation stays with the orchestrator, afterwards and in one lane at a time.
