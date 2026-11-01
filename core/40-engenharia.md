# 40 — Engineering & Design

Design rules that apply to any language.

## Anti-god-class / anti-god-function
Guide limits (adjustable per project, but violations **require justification**):

| Metric | Limit |
|---|---|
| Lines per class/module | ≤ ~300 |
| Lines per method/function | ≤ ~40 |
| Parameters per function | ≤ 4 (above that, group into an object/struct) |
| Cyclomatic complexity | ≤ 10 |
| Nesting depth | ≤ 3 |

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
