# 80 — AI-Assisted Coding Protocol

## 2. Pre-Completion Checklist

Before closing a coding task, the agent MUST:

1. **Build + tests**: run the project stack commands
   ([stacks/](~/.config/ai-standards/stacks)). Zero failures.
2. **Lint + formatting**: run the stack linter and formatter. Zero issues on new code.
3. **Security + vulnerabilities**: run the stack scanners. Zero issues.
4. **⚠️ SonarQube on changed files** (see [60-qualidade.md](~/.config/ai-standards/core/60-qualidade.md)):
   Analysis with preview project key; **zero new violations** on changed files.
   **This is the gate that breaks most often in CI — anticipate it locally.**

> If CI fails on the `new_violations > 0` gate, the agent **failed pre-completion** —
> should never have pushed without local SonarQube.

## 2a. Plan and delivery gates — every request runs the pedido protocol

Every request — feature, incremental piece, or minimal adjustment — becomes a
**pedido** before implementation: a plan with ordered priorities, restrictions,
measurable targets, verification, and done-when
([ref/pedido.md](~/.config/ai-standards/ref/pedido.md)). Read-only requests
with no actionable output (pure Q&A, one-off exploration) skip the gates;
an analysis that produces recommendations someone will act on keeps the
delivery gate over the report (and the plan gate when a plan is warranted —
scope and impact rule: [ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §4).
Dispatched subagent tasks inherit the parent's pedido.

Two gates apply to **every** artifact-changing request, simple or orchestrated:

1. **Plan gate**: the plan is reviewed by a fresh subagent with no session
   context (only the plan) before the first line of implementation.
2. **Delivery gate**: each delivery/phase is reviewed by a fresh subagent that
   receives only the diff, verification outputs, and acceptance criteria.

Both gates run the **blind review loop** until a fresh round returns zero
critiques, capped at 5 fresh rounds
([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3). While a gate is
unresolved (cap reached, escalated, or only self-reviewed), the work does not
advance past it and the status ceiling is `⚡ implemented`
([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3a). The protocol does
not replace the checklist in §2 — it runs before and after the implementation
that §2 closes.

## 2b. Hook bypass prohibited without user authorization

Agents never bypass; the human-only escape hatch and its mechanics are owned by
[30-git-workflow.md §7](~/.config/ai-standards/core/30-git-workflow.md#7-hook-bypass-ai_standards_skip--only-with-human-authorization)
(three conditions: human opt-in in the global `standards.env`, in-command
`AI_STANDARDS_SKIP=1`, auditable `AI_STANDARDS_SKIP_REASON` ≥ 15 chars). This
section is the agent-facing norm; that section owns the hook mechanics.

**Agents:**

1. **NEVER** export `AI_STANDARDS_SKIP`, `AI_STANDARDS_ALLOW_SKIP` or
   `AI_STANDARDS_SKIP_REASON` on your own initiative.
2. **NEVER** edit `standards.env` to enable `AI_STANDARDS_ALLOW_SKIP` without the user asking.
3. If a hook fails: **fix the failure** (PATH, tests, coverage, rebase) or **stop and
   ask** the user. Do not "push with skip and let CI validate".
4. Only use the **escape hatch** if the user **explicitly authorizes it in this session**
   (e.g., "you can use skip with reason X"), and even then the human must have
   `AI_STANDARDS_ALLOW_SKIP=1` in their local `standards.env`.

## 3. Separation of roles: do not implement and review the same code

An agent that **writes** code cannot be the **only** one to review it. Review
must be done by another agent (or shift, or human) who has no
stake in approving it.

**Every artifact-changing request runs the blind review loop** — a fresh
subagent with no session context reviews the plan before implementation and
each delivery before advance — and the loop ends only when a fresh round
returns **zero critiques** ([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §2–3). A **human reviewer who did not write the
artifact counts as an independent gate round** and satisfies the gate on its
zeroed round. Self-review is a declared fallback of last resort — ordered
subagent → human → self-review — used only when no subagent and no human are
available; it does not satisfy the gate, so the session reports the review as
not independently satisfied, and the status ceiling stays `⚡ implemented`
([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3a). An agent that
**skipped** an available reviewer must say so explicitly — that is a protocol
violation, not a fallback.

In orchestrated sessions (deepwork), this is mandatory — see
[ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md) rule 2. In simple sessions, if the agent implemented and no
subagent and no human were available, it **explicitly declares** that the review is self-review and what risks that
entails (e.g., "I had no independent review; I recommend human review before merge").

## 4. Validate E2E before declaring done

Before marking a change as "done" or asking the user for manual testing,
**validate it yourself, end to end** (canonical agent done-gate):

1. **Build**: compiles the project (stack command)
2. **Tests**: full suite, no filters that skip tests (if used, justify which were skipped)
3. **Real smoke test**: run the binary/CLI/service and exercise the feature
4. Report the result faithfully — if something failed, say it, with the output

"Compiles" ≠ "works". Unit test passes ≠ feature delivers value. The E2E
smoke test is the proof that the change does what it promises.

The delivery gate runs on top of this: a gate that ends unresolved (cap,
escalation, self-review) keeps the status ceiling at `⚡ implemented` — see
[ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3a and §5 below.

## 5. Honest status vs wishlist

When reporting progress (in PR body, progress file, or response to the user),
use these three levels (**canonical general definition** — every other page
links here and must not redefine):

| Status | Meaning | Criterion |
|---|---|---|
| ✅ tested | Works E2E + has a test that fails without the feature + passed the pedido delivery gate | E2E smoke + regression/feature test + a fresh zeroed review round ([ref/pedido.md](~/.config/ai-standards/ref/pedido.md) §3) |
| ⚡ implemented | Code exists and compiles, without E2E validation — also the **ceiling** when a gate is unresolved (cap, escalation, self-review-only) | Build passed |
| 📐 sketch / partial | Stub, no-op, "deferred", plumbing without activation | Types/interfaces only, or incomplete behavior |

`✅ tested` always includes the delivery gate — in deepwork (rule 3 of
[ref/deepwork.md](~/.config/ai-standards/ref/deepwork.md)) and in simple
sessions alike; a session without independent review reports at most
`⚡ implemented` and says so.

Overestimating scope breaks trust. If a feature is partial, say partial.
If it's a stub, say stub. The user decides whether to accept the partial or require the complete.

## 6. Plans and pending items become issues on the project forge

Whenever an agent session produces a **plan**, **pending inventory**,
**roadmap**, or **tracking of undelivered items**, it must
be registered as an **issue on the project forge** in the repository corresponding to the
project, so it can be resumed in future sessions by any agent.

A pedido plan that is **fully delivered inside the same session** (nothing
pending) does not need an issue — the rule targets plans that outlive the
session, matching the AGENTS.md wording ("outlive the session").

### Rules:
1. **Single issue per plan.** Be concise in the title, put the complete
   content in the body. Use markdown with sections and tables.
2. **Which agent creates it?** The agent that produced the plan (or the orchestrator,
   in case of deepwork). Do not delegate issue creation.
3. **Do not store only locally.** `~/.claude/plans/`, `~/.cursor/plans/`
   and similar directories are **session temporary cache**, not
   permanent storage. If the content is useful for future continuity,
   it goes to the forge.
4. **Issue is the source of truth.** If an issue exists, it supersedes
   any local plan on the same topic. The agent checks the project's open
   issues to know what is pending.
5. **Link in the body.** If the plan was generated by another agent (e.g., Cursor),
   mention the origin in the body (`Original plan: ~/.cursor/plans/...`).
6. **Update upon completion.** When an issue is concluded (items delivered),
   close the issue on the forge.

### How to create

Use the project's usual forge flow — on Gitea, the
[gitea-pr](~/.config/ai-standards/skills/gitea-pr/SKILL.md) skill or the Gitea API
(`POST /api/v1/repos/<owner>/<repo>/issues` with a token from `git credential-store`);
the same shape applies to GitHub/GitLab issues APIs. Do not invent ad-hoc curl
one-liners when a skill covers it.

### Exceptions
- Strictly disposable plans (e.g., one-off analysis without pending items) do
  not need an issue.
- Plans about infrastructure without a dedicated repo go to the environment's
  designated infrastructure repository — define it in your local overlay
  (`standards.env` / local instructions); this repo ships no default.

## 7. Every bug fix comes with a regression test

Canonical rule: [50-testes.md](~/.config/ai-standards/core/50-testes.md#bug-rule)
— **never** fix a bug without a failing test (red) first. The test stays as a
permanent guard.

Also applies to post-merge audit fixes: a fix without a regression test is debt
— the bug can return silently.
