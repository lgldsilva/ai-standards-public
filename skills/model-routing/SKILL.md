---
name: model-routing
description: >-
  Use when deciding whether to handle a task directly or delegate it to a
  subagent, and which one — lookups vs. design decisions vs. implementation
  vs. code review vs. security vs. ops. Applies to any task where cost/speed
  matters; routes across the ai-standards agent roster.
disable-model-invocation: true
---

# Model routing

The ai-standards agent roster (`~/.config/ai-standards/agents/`) is synced by `bin/sync-agents.sh` to `~/.config/opencode/agents/` and `~/.pi/agent/agents/` in full, and to `~/.claude/agents/` as a subset (`devops`, `git-ops`, `librarian`, `security`, `tester`; there, use the built-in `Explore`, `Plan`, `general-purpose` and `/code-review` for the rest). Each agent's `description` frontmatter field carries the actual trigger conditions — read it; it is the source of truth, not this table. Pick the right *agent*; the model tier comes from the harness config (Claude: `CLAUDE_MODEL_BY_AGENT` in `scripts/opencode-agent-transform.py`).

## Decision table

| Need | Agent | Why |
|---|---|---|
| Locate a file/symbol, check existence, trivial grep | `explorer` | Fast, cheap, no judgment needed |
| Evaluate a design/approach BEFORE writing code, choose between options, risk review of a plan | `oracle` | High-stakes judgment call, forward-looking, read-only |
| Write/edit code, well-scoped fix, small-to-medium refactor, add tests | `implementer` | Balanced default for "just do it" work once the approach is clear |
| Review a diff/PR/already-written code, pre-merge audit | `reviewer` | Independent audit, backward-looking |
| External docs/API lookup, upstream release notes, "how does library X do Y" | `librarian` | Answered by the internet or package docs, not this codebase |
| Test strategy, coverage gaps (≥90%), mutation/PBT, bug-first rule | `tester` | Quality evidence before merge |
| CVE/dependency/SBOM triage, security gates | `security` | OWASP dependency-check, Trivy, mitigation advice |
| Homelab, deploy, CI/CD diagnostics, Docker stacks | `devops` | Gitea Actions, Watchtower, remote ops |
| Worktree, commits, PR lifecycle, gate validation before push | `git-ops` | Conventional Commits, Gitea PR flow |

Some harnesses ship extra specialists of their own (e.g. Codex `designer`/`observer` for UI intent and image analysis); prefer those when present instead of stretching a roster agent out of its lane.

## Rules

- Smallest capable path: this is a cost/speed optimization, not an obligation. If spawning a subagent is pure overhead (a one-line answer, a single trivial edit), do it directly in the main session.
- `oracle` and `reviewer` serve opposite directions in time: oracle is consulted BEFORE code exists (plan/approach), reviewer AFTER code exists (diff/PR). A plan sent to `reviewer` or a diff sent to `oracle` is the wrong direction.
- `explorer` (codebase lookups) and `librarian` (external/internet lookups) are the two cheap lookups — don't send an external-docs question to `explorer` or a codebase question to `librarian`.
- Don't parallelize writers with overlapping file ownership. One owner per lane, and every delegated task spells out: objective, scope or paths, constraints, allowed edits, expected output, validation, and explicit non-goals. Keep raw logs and bulk exploration in subagent threads; return concise evidence to the main thread.
- If a task shape routes wrong repeatedly, fix the agent's `description` (or this table) rather than special-casing it in conversation — the routing criterion lives in one place.
- For large multi-phase, high-risk work where these agents must be orchestrated together with review gates, see [ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md) instead of routing task-by-task.
- For a single contested decision where one opinion risks anchoring on the wrong framing, see the `council` skill — but only when the cost of being wrong is high or the user explicitly asked for multiple opinions; council is not a routing shortcut.
