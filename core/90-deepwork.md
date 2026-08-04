# 90 — Deepwork (heavy session orchestration)

Rules for orchestration workflows (deepwork, grill, etc.) where a
**scheduler** delegates work to specialists (`@fixer`, `@designer`,
`@tester`, `@code-review`, `@oracle`). Applies to multi-phase sessions,
risky refactors, and any work where the orchestrator is not the
direct implementer.

Ops checklists (binary scan, debt grep, CI confirm, parallelism limits):
[ref/deepwork-ops.md](~/.config/ai-standards/ref/deepwork-ops.md).
Stack commands: [stacks/](~/.config/ai-standards/stacks).

## Core principle: the orchestrator does not implement

The orchestrator **plans, delegates, reviews, and decides** whether a phase is ready.
**Whoever implements is a specialist.** Whoever reviews is **another** specialist
(Rule 2). The orchestrator never plays two roles in the same cycle.

| Orchestrator | Specialist |
|---|---|
| Defines **what** and **why** (behavior spec) | Decides **how** to implement |
| Specifies contracts (interfaces, behavior, smoke test) | Writes the code |
| Runs E2E smoke test and reviews the diff | Writes unit tests |
| Decides if the phase is ready | Corrects based on review |

**Typical violation:** the orchestrator writes code in the fixer prompt
(micro-management) and then reviews what he himself dictated — review becomes
rubber-stamping, not auditing.

## Behavior spec, not implementation spec

The delegation prompt describes **expected behavior + contracts +
acceptance criteria + smoke test**. It does NOT include specific code.

```
## Spec: <feature>

Expected behavior: <what should happen, in prose>
Contracts: <input/output, interfaces, NON-GOALS>
Smoke test: <command that exercises the feature>
Acceptance criteria:
1. <measurable>
2. <measurable>
```

The specialist decides the data structure, algorithm, and names. The
orchestrator verifies whether it meets the criteria — not whether it followed
line-by-line instructions.

## The 5 rules

### Rule 1 — Every phase ends with an E2E smoke test

Before marking as complete, the phase is exercised with the **real binary**
(or CLI/MCP/HTTP), not just build + unit tests. Aligns with the general done-gate
in [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §4.

The smoke test is defined in the spec **before** implementation starts.

### Rule 2 — No phase is marked complete without independent diff review

AFTER implementation, the actual diff is reviewed by an agent who **did not**
implement the phase. The orchestrator only advances after a **GO** or
**GO-WITH-FIX with fixes applied** verdict.

The orchestrator **cannot** approve a diff that he himself specified and his
fixer executed — he is a stakeholder, not an auditor. General rule for all
sessions: [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §3.

### Rule 3 — Honest status (3 levels)

Use the **canonical status table** in
[80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §5
(`✅ tested` / `⚡ implemented` / `📐 sketch`).

**Deepwork overlay:** a phase is only `✅ tested` when §5 criteria hold **and**
independent review (Rule 2) passed. Without independent review, max status is
`⚡ implemented` (or declare self-review risk per §3).

### Rule 4 — Cross-cutting review before merge

Trace ONE complete flow that crosses all touched packages:

```
[input] → CLI/MCP → tool dispatch → execution → formatting → [output]
```

Catches bugs that cross packages (each package correct in isolation, integration broken).

### Rule 5 — Review decisions become explicit tracking

Every decision from `@oracle`/`@code-review` that says "do X, not Y" is recorded
in a tracking file and verified before closing the phase.

If tracking shows an unfulfilled decision, the phase does not close.

## Revised flow

```
1. Plan (orchestrator)
2. @oracle review of plan → adjustments
3. For each phase:
   a. Spec: behavior + contracts + smoke test (orchestrator)
   b. Implementation (@fixer — decides HOW)
   c. E2E smoke test against real binary (orchestrator RUNS)
   d. Independent diff review (@code-review / @oracle)
   e. Verify decisions against tracking (Rule 5)
   f. Fix if necessary (back to b or d)
   g. Only then: next phase
4. Cross-cutting flow test (Rule 4)
5. Ops close-out checklist (~/.config/ai-standards/ref/deepwork-ops.md)
6. Update honest status (Rule 3)
7. Merge (squash if binaries/cleanup — see ~/.config/ai-standards/ref/deepwork-ops.md)
```
