# Deepwork — multi-phase orchestration

For multi-phase sessions and risky refactors where an orchestrator delegates to
specialists. Roster names here are `agents/`: `implementer`, `reviewer`, `oracle`.
OpenCode's `oh-my-opencode-slim` calls them `@fixer`, `@code-review`, `@oracle` and
ships a `deepwork` skill; other harnesses have no such skill, so follow this page.

## Roles

The orchestrator plans, delegates, runs the smoke test and decides whether a phase is
ready. A specialist implements; a different one reviews. Prompts describe behavior,
not code: dictating code and then reviewing it turns review into rubber-stamping.

```
## Spec: <feature>
Expected behavior: <prose>
Contracts: <input/output, interfaces, NON-GOALS>
Smoke test: <command that exercises the feature>
Acceptance criteria: <measurable list>
```

## Rules

1. **Every phase ends with an E2E smoke test** against the real binary/CLI/HTTP, defined in the spec before implementation.
2. **Independent diff review** by an agent that did not implement the phase, run as the blind review loop of [ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3: a fresh reviewer each round that sees only the diff, verification outputs, and acceptance criteria — never the implementer's reasoning — and the phase advances only when a fresh round returns zero critiques, capped at 5 fresh rounds. GO (a zeroed round — the loop ends there) and GO-WITH-FIX (fixes applied, then a fresh zeroed round) are the two advancing outcomes; cap, escalation, or self-review leave the gate unresolved ([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3a) with status at most `⚡ implemented`.
3. **Honest status**: `✅ tested` also requires rule 2 here; the canonical
   three-level definition (including the unresolved-gate ceiling) lives in
   [core/80-ia-coding.md §5](~/.config/ai-standards/core/80-ia-coding.md) —
   this rule narrows, never redefines it.
4. **Cross-cutting review before merge**: trace one complete flow through every touched package, because each package can be right in isolation and broken together.
5. **Review decisions become tracking**: every "do X, not Y" from `oracle`/`reviewer` goes in a progress file and is verified before the phase closes.

## Flow

1. Plan, then `oracle` review of the plan as the blind review loop of
   [ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3 (fresh reviewer per
   round, cap 5, ends on a zeroed round).
2. Per phase: spec → implementation → smoke test run by the orchestrator →
   independent review (same loop) → verify decisions → fix **and re-review**
   until a fresh round returns zero critiques, or stop at the cap/escalation
   (§3a of pedido).
3. Cross-cutting flow test, close-out checklist, update status, merge.

## Close-out checklist

- **Real probe**: every new tool or surface is exercised by a real call, not only listed in `tools/list`.
- **Debt**: scan for `TODO`, `FIXME`, `deferred`, `HACK`, `placeholder`, `no-op` outside tests and vendor. Each hit gets a `📐` progress entry and a plan.
- **Inert stubs**: a function that is called but does nothing gives false confidence. Implement minimal behavior, or remove the call and mark `📐`.
- **Dead code**: new functions and types need production callers, not only tests.
- **Coverage on new packages** meets the floor before merge; Sonar on `main` is too late.
- **Timeouts**: every network or database call has a deadline.
- **Accidental binaries**: anything over 1 MB that is not a declared asset. Branches with binary or cleanup commits are squash-merged so the blobs never reach `main`.
- **PR body mirrors progress**: if progress says `📐`, the PR must not say `✅`.
- **CI picked up the push**: confirm within ~5 minutes through the API and `git ls-remote`.
- **Parallelism**: at most 2–3 implementers on one package or overlapping files; real parallelism is across disjoint packages.
