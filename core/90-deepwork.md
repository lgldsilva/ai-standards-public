# 90 — Deepwork (heavy session orchestration)

Rules for orchestration workflows (deepwork, grill, etc.) where a
**scheduler** delegates work to specialists (`@fixer`, `@designer`,
`@tester`, `@code-review`, `@oracle`). Applies to multi-phase sessions,
risky refactors, and any work where the orchestrator is not the
direct implementer.

## Core principle: the orchestrator does not implement

The orchestrator **plans, delegates, reviews, and decides** whether a phase is ready.
**Whoever implements is a specialist.** Whoever reviews is **another** specialist.
The orchestrator never plays two roles in the same cycle.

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
(or CLI/MCP/HTTP), not just `go build && go test`.

The smoke test is defined in the spec **before** implementation starts.

### Rule 2 — No phase is marked complete without independent diff review

AFTER implementation, the actual diff is reviewed by an agent who **did not**
implement the phase. The orchestrator only advances after a **GO** or
**GO-WITH-FIX with fixes applied** verdict.

The orchestrator **cannot** approve a diff that he himself specified and his
fixer executed — he is a stakeholder, not an auditor.

### Rule 3 — Honest status (3 levels)

The progress file uses:

| Status | Meaning | Criterion |
|---|---|---|
| ✅ tested | Works E2E + review passed | Smoke test + independent review |
| ⚡ implemented | Compiles, but without E2E smoke test nor review | `go build` passed |
| 📐 sketch | Stub, no-op, "deferred", skeleton | Only types/interfaces, no behavior |

`SearchMulti` without RRF → `📐 sketch (no RRF, deferred)`, not `✅`.

### Rule 4 — Cross-cutting review before merge

Trace ONE complete flow that crosses all touched packages:

```
[input] → CLI/MCP → tool dispatch → execution → formatting → [output]
```

Catches bugs that cross packages (e.g., `\x00` prefix that search added but
MCP never cleaned up — each package correct in isolation, integration broken).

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
5. Update honest status (Rule 3)
6. Merge (squash if there are binaries/cleanup — see below)
```

## Additional rules (gaps identified in audits)

### Squash-merge when there are binaries or cleanup

Branches with large binary or cleanup commits (e.g., `git rm --cached`)
use **squash-merge** — a normal merge carries the blobs to `main`
permanently.

### Pre-merge validation without `-short`

The full validation suite before merge uses `go test -race -shuffle=on
./...` **without `-short`**. `-short` skips important tests (e.g., watcher,
testcontainers). If `-short` is used, explicitly list which tests
were skipped and why.

### Real probe, not just registration

Every new tool/surface is exercised via a **real call** (CLI, JSON-RPC,
HTTP), not just listed in `tools/list`. A harness that only checks registration is
insufficient.

### `// deferred` / `// TODO` comments require tracking

Code with `// deferred`, `// TODO`, `// hook for future`, `// placeholder`
without a corresponding entry in the progress file is **invisible debt**. Every
such marker needs a line in the progress file with status 📐.

### New package coverage BEFORE merge

New package (`internal/<new>/`) must hit **≥90% coverage before
merge**, not later on main. Sonar's gate catches it on main, but that's too late.

### Explicit timeout on every network/DB operation

Every network or database syscall has a **timeout via context** (e.g., 5s for status,
30s for index). CLI commands that touch the backend without a configured timeout
freeze the UX (real case: `repo info` froze for 60s without Postgres).

### `git ls-files` check before committing

Before committing, check for accidental binaries:

```bash
git ls-files | xargs -I{} sh -c 'test -f "{}" && sz=$(wc -c < "{}") && [ "$sz" -gt 1048576 ] && file --mime "{}" | grep -qv "text/" && echo "BINARY: {} ($sz bytes)"' 2>/dev/null
```

Binaries >1MB that are not declared assets (images, fonts) are
suspicious of accidental commit.

### PR body reflects the progress file

If the progress file says `📐 sketch`, the PR body does **not** say `✅`. The PR body is
an honest mirror of the actual status — overestimating scope breaks trust in
review.

### Dead code check: "is this function called in production?"

Before closing a phase, verify that created functions/types are actually
called in production paths (not only in tests). Dead code in production
(`NewChatRAGBackend`, unused `ToolResult`) is a symptom of a half-done feature.

```bash
# Go: list exported functions never referenced outside _test.go
grep -rn 'func New\|func (' --include='*.go' | grep -v '_test.go'
```

Manual review: each new exported function has at least one production caller.

### Don't ship inert stubs

If a function is **called** but does **nothing** (e.g., `applyQueryRouting` with
empty switch of only comments), it's a trap — looks functional but
delivers nothing. Two honest options:

1. **Implement** the behavior (even if minimal)
2. **Remove** the call and mark the feature as `📐 sketch` in progress

Shipping inert stub = worse than not having the function (gives false confidence).

### Verify CI picked up the push

After `git push`, do not assume CI ran. Check within 5 min:

```bash
# If status returns empty/"?" after 5 min, the runner may be offline
git ls-remote origin refs/heads/<branch>   # confirms the push arrived
# + check CI status via API or UI
```

Push without CI confirmation = blind merge.

### Audit debt before merge

Before merge, scan for invisible technical debt:

```bash
grep -rn '// TODO\|// FIXME\|// deferred\|// HACK\|// placeholder\|// no-op' \
  --include='*.go' | grep -v '_test.go' | grep -v vendor/
```

Each occurrence needs an entry in the progress file with status 📐 and a plan.
Debt without tracking is invisible debt that becomes a bug in production.

### Parallelism limit per package

Do not launch more than **2-3 fixers in parallel** on the same package or with
overlapping files — causes merge conflicts and filesystem race
conditions. Real parallelism is across disjoint packages, not within the same one.
