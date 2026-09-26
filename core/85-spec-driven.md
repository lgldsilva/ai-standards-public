# 85 — Spec-Driven Development (spec-kit)

**Spec-Driven Development (SDD)** inverts the usual order: the specification is
the artifact you maintain, and the code is what serves it. The tool is GitHub's
[spec-kit](https://github.com/github/spec-kit) — the `specify` CLI, already
installed on both machines.

Operational reference (commands, `.specify/` tree, integrations, extension
mechanism): [ref/95-spec-kit.md](~/.config/ai-standards/ref/95-spec-kit.md).

> **SDD is optional.** It is a heavier process that buys alignment when the
> requirement is genuinely uncertain. Applying it to a two-file change is
> over-engineering — itself a smell under
> [40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md).

---

## 1. When to use it — and when not to

| Use SDD | Do **not** use SDD |
|---|---|
| Feature that crosses modules/services | Bug fix — [50-testes.md](~/.config/ai-standards/core/50-testes.md) already mandates the failing test first |
| Requirement is ambiguous and needs clarifying before code | Requirement is obvious (standard CRUD, mechanical refactor) |
| Greenfield: new project or new subsystem | Throwaway prototype / spike |
| Work another agent or session will pick up later | Change touching 1–2 files |
| Compliance/security work that must show its reasoning | Open-ended exploration that cannot be specified yet |

If in doubt, **ask the user** instead of unilaterally generating ~1.300 lines of
markdown for a small task. The known failure mode of SDD is exactly this:
waterfall-shaped overhead on work that did not need it.

## 2. Precedence: the constitution is a projection, not a rival source

`.specify/memory/constitution.md` lives **inside the project**; ai-standards is
normative **across** projects. Therefore:

1. The constitution **never contradicts** `core/*.md`. Where they diverge,
   ai-standards wins and the constitution is corrected — not the other way round.
2. A project constitution may be **stricter** (e.g. coverage ≥ 95%), never laxer.
3. Seed it from the canonical template — do **not** leave the
   `[PRINCIPLE_1_NAME]` placeholders from upstream:

   ```bash
   ~/.config/ai-standards/bin/spec-init.sh          # --check to inspect first
   ```

   The template lives at
   [templates/spec-kit/constitution.md](~/.config/ai-standards/templates/spec-kit/constitution.md).

## 3. The existing rules do not go away

SDD adds phases; it removes no gate. Mapping:

| spec-kit phase | Rule that still applies |
|---|---|
| `/speckit.specify` | Behavior, not implementation — same contract as the "behavior spec" in [90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md) |
| `/speckit.plan` | Query **ai-memory** (and search the code) before proposing architecture ([10-memoria.md](~/.config/ai-standards/core/10-memoria.md), principle 7) |
| `/speckit.tasks` | The task list is a plan → **open a Gitea issue** ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §6) |
| `/speckit.implement` | Pre-completion checklist (§80.2) + **whoever implements does not review** (§80.3) |
| `/speckit.analyze` / `/speckit.converge` | Do **not** replace the E2E smoke test (§80.4) nor independent diff review ([90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md) Rule 2) |

The `.specify/extensions.yml` shipped by `spec-init` wires these reminders into
spec-kit's own hooks, so they fire inside the flow instead of relying on memory.

## 4. Artifact conventions

- `specs/NNN-<feature>/` is **committed on the feature branch**, never on `main`
  directly ([30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md)).
- `tasks.md` uses the same **honest 3-level status** as everything else
  ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §5):
  `✅ tested` / `⚡ implemented` / `📐 sketch`. A task marked done whose
  code is a stub is a lie in a file, which is worse than a lie in a chat message.
- A **stale spec is a trap**: agents follow a confident-looking outdated plan.
  When the code diverges from the spec, fix the spec in the same PR or delete it.
- `.specify/` and `specs/` are project artifacts — they belong to the project
  repository, not to ai-standards.
