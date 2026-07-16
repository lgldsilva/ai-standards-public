# 40 — Engineering & Design

Design rules that apply to any language.

## SOLID (what violates each principle)

| Principle | Meaning | Violated when… |
|---|---|---|
| **S** — Single Responsibility | One unit, one reason to change | A class does parsing **and** persistence **and** business logic |
| **O** — Open/Closed | Extend without modifying | Every new case requires editing an existing giant `switch`/`if` |
| **L** — Liskov Substitution | Subtype replaces base type without surprises | Subclass throws `UnsupportedOperation` on an inherited method |
| **I** — Interface Segregation | Small, specific interfaces | Implementation is forced to stub methods it doesn't use |
| **D** — Dependency Inversion | Depend on abstractions, inject dependencies | `new ConcreteService()` inside business logic (instead of injecting) |

## Anti-god-class / anti-god-function
Guide limits (adjustable per project, but violations **require justification**):

| Metric | Limit |
|---|---|
| Lines per class/module | ≤ ~300 |
| Lines per method/function | ≤ ~40 |
| Parameters per function | ≤ 4 (above that, group into an object/struct) |
| Cyclomatic complexity | ≤ 10 |
| Nesting depth | ≤ 3 |

God class symptoms to avoid: a class that "knows everything," many unrelated fields,
methods that operate on disjoint subsets of fields (a sign they're ≥2 classes).

## Code smells: zero tolerance **without justification**
Don't leave smells (duplication, dead code, magic numbers, orphan `TODO`, empty catch,
high coupling). If a smell is **deliberate and necessary**, document the reason:

- In code, on the line of the finding: `// NOSONAR: <objective reason>` (or `@SuppressWarnings("...") // reason`).
- For larger decisions: an **ADR** (Architecture Decision Record) in `docs/adr/`.

A smell without justification is a defect — treat it as such.

## Mandatory hooks
Every repository operates under this standard's git hooks (global `core.hooksPath`). Do not
disable them; if a project needs extra checks, add a **local** hook that will be
chained (see [30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md#6-hook-chaining)).

## Complementary principles
- **DRY**, but without premature abstraction (rule of three).
- **YAGNI** — don't build what nobody asked for.
- **Explicit boundaries** — separate domain from infrastructure (ports & adapters / hexagonal when it makes sense).
- **Don't swallow errors** — handle or propagate with context; never a silent `catch {}`.
