# 95 — spec-kit (operational reference)

How GitHub's [spec-kit](https://github.com/github/spec-kit) works in practice.
**When** to use it (and when not to) is normative and lives in
[core/85-spec-driven.md](~/.config/ai-standards/core/85-spec-driven.md).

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

Hence the rule in [core/85](~/.config/ai-standards/core/85-spec-driven.md): SDD is
for genuinely uncertain, cross-cutting work. For a bug fix the red-test-first rule
in [50-testes.md](~/.config/ai-standards/core/50-testes.md) already does the job.

## 7. Sources

- <https://github.com/github/spec-kit> · <https://github.com/github/spec-kit/blob/main/spec-driven.md>
- <https://github.github.io/spec-kit/> (installation, core command reference)
