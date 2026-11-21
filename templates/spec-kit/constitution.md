# [PROJECT_NAME] Constitution

> Seeded from **ai-standards** (`templates/spec-kit/constitution.md`) by
> `bin/spec-init.sh`. This file is a **projection** of the cross-project rules in
> `~/.config/ai-standards/core/` onto this repository — it never contradicts
> them. A project may be *stricter* than what follows; never laxer.
>
> Only `[PROJECT_NAME]`, the stack line under "Additional Constraints" and the
> dates in the footer are meant to be filled per project. If you weaken a
> principle, say so explicitly under Governance with the reason.

## Core Principles

### I. Test-First, red before green (NON-NEGOTIABLE)

Every bug fix starts with a test that **reproduces the bug and fails** on the
current code. Only then does the fix land. Without the initial red there is no
proof that the test detects the defect, nor that the fix addresses the real cause.
The test stays in the suite as a permanent regression guard.

For new behavior: the full pyramid — unit (the bulk, no I/O), integration (real
DB/HTTP/queue), e2e (few, critical paths) — plus **mutation testing** and
**property-based testing** for business logic. Coverage is a floor, not a target:
**≥ 90% line and branch**. 100% coverage with weak tests still fails mutation.

### II. Design that can be changed

SOLID is respected. No god classes or god functions: guide limits are ~300 lines
per class/module, ~40 per function, ≤ 4 parameters, cyclomatic complexity ≤ 10,
nesting ≤ 3. Domain is separated from infrastructure. Errors are handled or
propagated with context — never a silent `catch {}`.

DRY without premature abstraction (rule of three). YAGNI: nothing gets built that
nobody asked for. Over-engineering is a smell, including applying a heavier
process than the change deserves.

### III. Every exception is justified in writing

A code smell without justification is a defect. Deliberate exceptions carry
`// NOSONAR: <objective reason>` at the finding, or an ADR under `docs/adr/` for
larger decisions. "It was faster this way" is not a reason; "the alternative
costs an extra round-trip per request, measured at X" is.

### IV. Gates are part of writing the code

The author runs the gates and fixes what they report **before** asking for review:
build, tests, lint/format, the stack's security scanners, and **SonarQube on the
changed files**. Zero new bugs and vulnerabilities; zero high-severity CVEs
(CVSS ≥ 7) without a documented, linked mitigation. Quality is not a final stage.

### V. Honest status

Three levels, used verbatim in `tasks.md`, PR bodies and progress files.
Canonical definition lives in [core/80-ia-coding.md §5](~/.config/ai-standards/core/80-ia-coding.md); this table restates it:

| Status | Criterion |
|---|---|
| ✅ tested | Works E2E, has a regression test, **and** passed the delivery gate (fresh zeroed review round — [ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3) |
| ⚡ implemented | Compiles, no E2E smoke or gate — the ceiling when a gate is unresolved (details canonical in core/80 §5) |
| 📐 sketch | Stub, no-op, deferred, skeleton |

"Compiles" ≠ "works". A unit test passing ≠ the feature delivering value.
Overstating scope destroys trust in review. Shipping an inert stub — a function
that is called but does nothing — is worse than not having the function, because
it gives false confidence.

## Additional Constraints

- **Stack:** `[STACK]` — follow the matching appendix in
  `~/.config/ai-standards/stacks/` for concrete commands.
- Configuration comes from the **environment**, never from code. Secrets never
  reach the repository.
- Every network or database call has an explicit **timeout**.
- Logs are structured to stdout; a **correlation id** is propagated end to end.

## Development Workflow

- Branch from an up-to-date `main` (`ai-standards new-worktree <name>`);
  integrate the base before committing. **Never commit directly to `main`.**
- **Conventional Commits**, enforced by the `commit-msg` hook.
- The ai-standards git hooks are active in every repository and are **not**
  bypassed. `AI_STANDARDS_SKIP` requires explicit human authorization; an agent
  never sets it on its own initiative.
- **Whoever implements does not review.** Review comes from another agent, shift
  or human. If a change was self-reviewed, that is stated in the PR along with
  the risk it carries.
- Plans, pending inventories and roadmaps become **issues in Gitea** — local
  session files are cache, not storage.

## Governance

This constitution is subordinate to `~/.config/ai-standards/core/`. In a
conflict, ai-standards wins and this file is corrected.

Every PR verifies compliance. Complexity must be justified. Amendments are
recorded here with their reason and take effect from the version below —
prefer superseding a principle with a new one over silently rewriting history.

**Version**: [CONSTITUTION_VERSION] | **Ratified**: [RATIFICATION_DATE] | **Last Amended**: [LAST_AMENDED_DATE]
