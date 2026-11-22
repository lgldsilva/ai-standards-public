# 95 — spec-kit (operational reference)

How GitHub's [spec-kit](https://github.com/github/spec-kit) works in practice.
**When** to use it (and when not to) is normative and lives in
the policy section at the end of this page.

Installed on both machines at `~/.local/bin/specify` (**v0.12.17**, via
`uv tool install specify-cli`). Already initialised in `jackui` and `semidx`.

---

## 1. The idea

SDD inverts the usual hierarchy: the **specification** is the maintained artifact
and code is generated to serve it, rather than the spec being a stale document
that trails the code. The bet is that a precise, versioned spec keeps intent and
implementation aligned across sessions and agents.

## 2. Commands

Installed per project, per agent. Under Claude Code they arrive as skills in
`.claude/skills/speckit-*/SKILL.md`; invocation form varies by harness
(`/speckit-plan`, `$speckit-plan`, `/skill:speckit-plan`).

| # | Command | Purpose |
|---|---|---|
| 1 | `/speckit.constitution` | Project principles that all later phases must honour |
| 2 | `/speckit.specify` | Requirements in natural language — the *what* and *why*, not the *how* |
| 3 | `/speckit.clarify` | Resolve ambiguities through targeted questions |
| 4 | `/speckit.plan` | Tech stack and design artifacts |
| 5 | `/speckit.checklist` | Validate requirement completeness/clarity/consistency |
| 6 | `/speckit.tasks` | Break the plan into ordered, parallelisable tasks |
| 7 | `/speckit.analyze` | Cross-artifact consistency (spec ↔ plan ↔ tasks) |
| 8 | `/speckit.implement` | Execute the tasks |
| 9 | `/speckit.converge` | Check the codebase still matches the specs |
|  + | `/speckit.taskstoissues` | Export tasks as issues |

Short path for smaller features: `specify → plan → tasks → implement → converge`.

## 3. Layout

```
.specify/
  memory/constitution.md      ← project principles (seeded by bin/spec-init.sh)
  templates/                  ← constitution, spec, plan, tasks, checklist
  scripts/bash/               ← create-new-feature.sh, setup-plan.sh,
                                setup-tasks.sh, check-prerequisites.sh, common.sh
  integrations/<agent>.manifest.json   ← files each integration owns, with hashes
  workflows/speckit/workflow.yml       ← full cycle with review gates
  extensions.yml              ← hook registry (ai-standards installs ours here)
  init-options.json           ← ai, script flavour, feature numbering
specs/NNN-<feature>/
  spec.md  plan.md  tasks.md  research.md  data-model.md  contracts/  quickstart.md
```

`specs/` and `.specify/` belong to the **project** repository.

## 4. CLI

```bash
specify init --here --ai claude     # scaffold in place
specify check                       # prerequisites
specify integration list|add        # per-agent command/skill sets
specify extension list|add|search   # extensions (catalog or --from <zip-url>)
specify workflow                    # run the full SDD cycle with gates
specify self                        # check/upgrade the CLI itself
```

`jackui` currently has integrations installed for **claude, grok, cursor-agent,
opencode, agy, codex, copilot** — command coverage differs per agent, so a
harness may expose fewer than the nine commands.

## 5. Extension hooks — how ai-standards plugs in

`.specify/extensions.yml` is the supported extension point: every `speckit-*`
skill reads it before running and looks for `hooks.<event>`.

```yaml
hooks:
  before_implement:
    - extension: ai-standards
      command: spec-kit.gates    # rendered as /spec-kit-gates (dots → hyphens)
      description: ...
      prompt: ...
      optional: false            # false ⇒ the agent MUST run it and wait
      enabled: true
      priority: 100
```

Two behaviours worth knowing:

- `optional: true` ⇒ the agent prints the prompt and the command; the user decides.
  `optional: false` ⇒ the agent emits `EXECUTE_COMMAND` and actually invokes it.
- A hook that declares a non-empty `condition` is **skipped** by the agent, which
  leaves evaluation to the HookExecutor. Our hooks therefore declare none.

Installed by [bin/spec-init.sh](~/.config/ai-standards/bin/spec-init.sh) from
`templates/spec-kit/extensions.yml`; the target is the
[spec-kit-gates](~/.config/ai-standards/skills/spec-kit-gates/SKILL.md) skill.

## 6. Known limits — read before applying it everywhere

| Limit | Consequence |
|---|---|
| Waterfall-shaped overhead | A trivial feature can produce ~1.300 lines of markdown |
| Agents treat specs as suggestion | Adherence is partial; a **stale** spec is followed confidently and misleads |
| No reverse engineering | Brownfield adoption means writing the spec by hand |
| Spec refresh is awkward | Iterating post-`plan` tends to mean regenerating artifacts; specs conflict in teams |
| Uneven agent support | Some integrations expose only part of the command set |

Hence the rule in the policy section below: SDD is
for genuinely uncertain, cross-cutting work. For a bug fix the red-test-first rule
in [50-testes.md](~/.config/ai-standards/core/50-testes.md) already does the job.

## 7. Sources

- <https://github.com/github/spec-kit> · <https://github.com/github/spec-kit/blob/main/spec-driven.md>
- <https://github.github.io/spec-kit/> (installation, core command reference)

---

# When and how to apply it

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
| `/speckit.specify` | Behavior, not implementation — same contract as the "behavior spec" in [ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md) |
| `/speckit.plan` | Query **ai-memory** (and search the code) before proposing architecture (the overlay's memoria page, when installed — query the configured ai-memory scopes). A spec-driven plan **is** the pedido plan (§1 of [ref/pedido.md](~/.config/ai-standards/ref/pedido.md)): it must carry the same 8 sections; the plan gate reviews it as usual |
| `/speckit.tasks` | The task list is a plan → **open a forge issue** when the work outlives the session ([80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §6); a plan fully delivered in the same session is exempt |
| `/speckit.implement` | Pre-completion checklist (§80.2) + **whoever implements does not review** (§80.3) |
| `/speckit.analyze` / `/speckit.converge` | Do **not** replace the E2E smoke test (§80.4) nor the blind review loop of the delivery gate ([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3, [ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md) rule 2) |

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
