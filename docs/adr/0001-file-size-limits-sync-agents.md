# ADR 0001 — file-size limits and the monolithic sync-agents.sh

**Status:** accepted

## Context

`core/40-engenharia.md` sets file ≤ ~300 lines (justified exceptions allowed via
`NOSONAR` or an ADR here). The OSS cross-model review (Opus M14) measured
`bin/sync-agents.sh` at ~1440 lines and 18 other files above 300, none with a
justification on record — the repo failed its own rule silently.

## Decision

- **Normative files** (core/, ref/, agents/, skills/, AGENTS.md) stay under the
  limits; `AGENTS.md` is additionally capped by `tests/test-docs-integrity.sh`
  (3072 bytes) because every harness session pays for it.
- **`bin/sync-agents.sh` stays monolithic on purpose** (this ADR): it is a deployment
  script that wires one managed block/config into the full harness fleet (see
  the README "Bypass guard" row and sync targets for the current count); splitting it
  per harness (`bin/lib/harness-*.sh`) would multiply the failure surface
  (each harness step shares `upsert_block`/`ensure_symlink`/`deploy_*` helpers,
  `MODE`/`DRIFT`/`FAILED` state) without making any single step simpler. The
  split is deferred until a harness needs isolation from the shared state —
  the trigger to revisit, not a taste preference.
- **Test scripts** may exceed 300 lines when each test block is an independent
  scenario; the file is a suite, not a unit.

## Consequences

- The review finding is acknowledged instead of silently violated; future
  changes to `sync-agents.sh` carry this ADR's context.
- A per-harness refactor remains open work with a concrete trigger (new
  harness needing different state handling), not immediate.
- Adding another oversized file without an ADR here is a review-blocking
  finding.
