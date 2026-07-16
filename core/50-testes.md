# 50 — Tests

Every business logic needs tests. The concrete commands per language are in the
[stacks/](~/.config/ai-standards/stacks) appendices.

## Test pyramid
```
        ╱ E2E ╲          few, expensive, real end-to-end flow
      ╱─────────╲
    ╱ Integration  ╲     real modules together (DB, HTTP, queue)
  ╱─────────────────╲
 ╱    Unit (base)    ╲   many, fast, isolated
```
- **Unit:** fast, no I/O, isolate a single unit. The bulk of the suite.
- **Integration:** real components communicating (database in container, real HTTP, etc.).
- **E2E:** the system as the user sees it. Few, covering the critical paths.

## Required types for business logic
- **Mutation testing:** introduces defects in the code and requires tests to catch them.
  Measures test *quality*, not just coverage. Mutation score target agreed upon per project.
- **Property-based (PBT):** validates properties over randomly generated inputs
  (invariants, idempotence, round-trip serialization) instead of just specific examples.

## Minimum coverage
- **≥ 90%** **line and branch** coverage (configurable via `COVERAGE_MIN`, default 90).
- Coverage is a floor, not a target — 100% coverage with weak tests still fails mutation.
- The `pre-push` hook checks coverage and **blocks** below the minimum (degrades with a warning if the tool is not available).
- **Per-repo scope (Go):** commit `.ai-standards.env` with `COVER_PKGS` (or `COVERAGE_PKGS`) listing the pure-logic packages that must meet the floor. The hook still race-tests `./...` for correctness; packages with live I/O (TUI, package managers, shell-outs) can stay race-tested without inflating the denominator. Align with CI / Sonar `coverage.exclusions`. Without `COVER_PKGS`, pre-push measures everything except `COVERAGE_EXCLUDE` (default `/(cmd|deploy)/`).

## Bug rule: regression test **before** the fix (mandatory)
Every bug found **requires**, in this order:
1. **Write a test that reproduces the bug** and **fails** on the current code (red). This
   *proves* the bug exists and the test detects it.
2. **Only then** fix the code until the test passes (green).
3. Keep the test in the suite as a permanent guard against regression.

Never fix a bug without first having a failing test that proves it — without the initial red,
there is no proof the test catches the defect nor that the fix addresses the right cause.

## "Test before delivering" discipline
Before declaring a change ready or asking the user for manual testing, **validate it yourself, E2E**:
build, test suite, and when applicable `curl`/logs/real execution. Report the result
faithfully — if something failed, say so, with the output.

## What to always test
- Happy paths **and** error paths.
- Edge cases (empty, null, numeric limits, concurrency).
