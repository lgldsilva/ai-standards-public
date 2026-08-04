# Audit: ai-standards rules redundancy & token economy

**Date:** 2026-08-04  
**Scope:** full core + ref + stacks + managed skills + third-party skill cross-check  
**Goal:** minimize always-paid LLM context without losing normative force

---

## 1. How content reaches the LLM

| Source | Load mode | Approx size |
|---|---|---|
| `AGENTS.md` (via `@` import / symlink) | always | 78 lines |
| `core/*.md` | **claimed** "always loaded" in AGENTS index; mechanically **on-demand** unless agent expands links | 912 lines if fully loaded |
| ai-memory MCP server instructions | always (runtime inject) | large (tool schemas + routing) |
| `ref/`, `stacks/`, `skills/` | on-demand | varies |
| Skill descriptions in agent catalog | always (catalog list) | many short descriptions |
| Skill bodies | only when skill invoked | — |

**Implication:** biggest wins = (a) reduce what agents are told is mandatory core, (b) stop paying twice for ai-memory routing, (c) demote advisory core to appendix, (d) slim invoke-time skill restatements that duplicate always-loaded core.

---

## 2. Redundancy table (confirmed)

| Rule | Locations | Severity | Single source of truth |
|---|---|---|---|
| Validate E2E / test before delivering | AGENTS; `00-perfil`; `50-testes`; `80` §4 | med | **Oracle:** `80` §4 canonical agent done-gate; others cross-ref |
| Honest status ✅/⚡/📐 | `80` §5; `90` Rule 3; `85` §4 | med + **drift** | `90` Rule 3 (includes review). Others → cross-ref only. **Fix drift:** 80 currently omits "review passed" for ✅ |
| Bug regression test first | `50`:30-38; `80` §7; `85`:22 (ok ref) | med | `50` Bug rule. Collapse `80` §7 to one-line + post-merge note |
| AI_STANDARDS_SKIP | AGENTS p1; `30` §7; `80` §2b | med | `30` §7 mechanics. `80` §2b keeps only agent ban on editing `standards.env` |
| No implement+review same code | `80` §3; `90` core + Rule 2 (internal dup) | high | `80` §3 general; `90` Rule 2 only (trim core principle block) |

---

## 3. Scope leaks (ops in core)

| Content | Where | Move to |
|---|---|---|
| Gitea issue curl API | `80`:103-110 | skill `gitea-pr` (exists); keep normative "plans → issues" in core |
| Sonar CE CI block | `60`:16-33 | `ref/80-sonar-ce-ci.md` (already exists) |
| COVER_PKGS Go detail | `50`:28 | `stacks/go.md` (already has it) |
| Additional rules bulk (~107 lines, many Go) | `90`:112-219 | generic → `ref/deepwork-ops.md`; Go cmds → `stacks/go.md` |

---

## 4. ai-memory double-pay

`core/10-memoria.md` §§2–4, §6 (~100+ lines) restate tool routing already injected by the ai-memory MCP server every session.

**Keep in core/10:** three-layer table, scope rules (cwd default), session protocol *triggers* (when to call), durable path conventions (short), self-learning distinction (§5), anti-pattern one-liners, pointer to `ref/86-ai-memory-ops.md`.

**Cut:** full tool table mirroring MCP schemas; long write-convention prose already in MCP.

---

## 5. Skill overlap (Lane B)

| Skill | Overlap | Action in this PR? |
|---|---|---|
| `skills/semantic-search` vs `ref/90-semidx` | HIGH verbatim | **Yes** — slim skill → trigger + pointer to ref |
| `code-review` (global `~/.agents`) vs core 50/60/80 | MED gate restatement | **No** (outside repo) — recommend only |
| `deepwork` (opencode) vs `core/90` | MED rules restatement | **No** (outside repo) — recommend only |
| worktrees, self-learning, verification-planning, caveman, frontend-* | LOW/NONE | leave |
| gitea-pr, homelab-cicd, etc. | NONE | leave |

**Index drift:** `AGENTS.md` + `skills/README.md` list 6 skills; disk has 9 (missing frontend-design, vercel-react-best-practices, web-design-guidelines). Wording "symlinks" may be hardlinks — fix wording to "synced links".

---

## 6. Recommended core layout (aggressive, refined by audit)

| Action | Rationale |
|---|---|
| **Demote** `70-patterns.md` from Core table → Appendices (on-demand) | Advisory vocabulary, not obligation (self-described). Saves ~62 always-claimed lines. **Prefer demote over merge with 40** (normative vs advisory mix smell) |
| Keep `40-engenharia.md` as design principles (normative) | Unchanged role |
| Slim `10-memoria.md` | Double-pay with MCP |
| Slim `60-qualidade.md` | Point to ref for Sonar CE |
| Slim `80-ia-coding.md` (keep name; rename deferred) | Drop curl; collapse §7; §5 = status canonical; 90 Rule 3 overlay |
| Slim `90-deepwork.md` | Move Additional rules out |
| Dedupe cross-refs as in §2 | Single sources |
| Update AGENTS.md index + principles (keep short exec summary) | Reflect demotions |
| Slim `skills/semantic-search` | Managed skill in-repo |
| Fix skills README + AGENTS skill table | Index drift |

**Target core always-claimed line count:** ~912 → ~550–650 (estimate).

---

## 7. Out of scope / follow-ups

- Edit opencode `deepwork` skill and global `code-review` skill (different trees; recommend after merge).
- Change ai-memory MCP server inject text (upstream product).
- Caveman compression of remaining core prose (optional later).

---

## 8. Evidence sources

- Lane A: `ses_032e814ddffe41hAF4bvromYng`
- Lane B: `ses_032e814c7ffeUdiKLPJWrpwwz3`
- Progress: `.slim/deepwork/rules-redundancy.md`
