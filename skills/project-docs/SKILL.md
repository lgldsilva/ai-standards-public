---
name: project-docs
description: "Write or improve a software project's documentation \u2014 README, ARCHITECTURE.md, design/decision docs, and a docs/ tree \u2014 following a proven, navigable-markdown model (the akitaonrails\/Fabio Akita style: clean headings, ASCII diagrams not mermaid, tables, README-vs-docs separation, decisions backed by the concrete bug that forced them). Use when the user asks to write\/improve a README, document a project, add ARCHITECTURE\/CONTRIBUTING\/ADR docs, or `make the docs better`."
---

# project-docs — documenting a project well

A replicable documentation model distilled from Fabio Akita's (akitaonrails) recent,
heavily-documented repos (ai-memory, ai-jail, ai-usagebar, frank_fbi). Philosophy he
states explicitly: *"simple text almost always solves more than fancy architecture —
markdown, grep, SQLite, long context, and good files in `docs/` take you far."* So:
plain navigable markdown, no special tooling, no rendered-diagram dependencies.

## Core principles (the non-negotiables)

1. **README is operational and concise; `docs/` is long-form.** The README gets
   someone running fast and links out. Deep rationale, research, and architecture live
   in `docs/`. Say so explicitly in `ARCHITECTURE.md`.
2. **Diagrams are ASCII box-and-arrow, NOT mermaid.** They render in every viewer,
   diff cleanly, and never depend on a renderer. One data-flow diagram in the README
   (for an app/service) and/or in `ARCHITECTURE.md`.
3. **Clean headings.** No decorative emoji in `## Section`. Emoji only when *semantic*
   (a ✅/🚨 verdict line, a `> [!NOTE]` callout). No Table of Contents — trust the
   viewer's outline.
4. **Tables everywhere structured data appears** — config fields, CLI flags, env vars,
   and a "support/capability matrix" when there are multiple platforms/providers/modes.
5. **Decisions are backed by receipts.** Don't argue from abstract first principles —
   cite the concrete bug/incident/issue that forced the decision, and name the rejected
   alternative's failure mode.
6. **Badges are sparse: at most 3** — project status, language/runtime version,
   license. Often zero. Never a wall of badges.
7. **License is always the last section, as an H2.**

## README structure

Open with `# name` then a **one-sentence tagline** (no heading): *what it is + for whom
+ the key stack/platform in parentheses*. No preamble. Then order sections **by what
the reader wants first**, picking the archetype:

### Archetype: app / service (web app, server, pipeline)
```
# name
<one-sentence tagline>
<≤3 badges>
> short "what & why" blockquote
## How it works        ← ASCII data-flow diagram + numbered layers/stages if a pipeline
## Features            ← bullets, or a table
## Stack               ← table: layer | tech
## Requirements
## Quick start         ← 1–3 commands to run it
## Configuration       ← table: variable | default | purpose  (+ a config-file example)
## Deployment          ← subsections: Local  /  Production
## Architecture        ← short map + link to docs/ARCHITECTURE.md
## Security            ← defense layers + an explicit "what it does NOT protect"
## Roadmap             ← checkboxes
## Docs                ← table linking docs/*
## License
```

### Archetype: CLI tool
Put **Install right after the tagline** (the reader wants to install). One `###`
subsection per install method, ordered convenient→manual (Homebrew → package mgr →
language installer → Nix → release binary → from source). Then `## Usage` split into
**Commands / Options / Examples** (Commands & Options as tables; Examples simple→complex).

## docs/ tree

Granular, one file per topic. `kebab-case.md`, semantic prefixes (`research-`,
`issues-`). Two anchor files in CAPS: `README.md` and `ARCHITECTURE.md`.

- **`ARCHITECTURE.md`** — the canonical "what is this and how is it shaped". Suggested
  spine: `Purpose → Data flow (ASCII) → Component map (table per package/module) →
  Storage/State → Request & auth model → Cross-cutting invariants → Configuration →
  Reading order`. **Always end with "Reading order"**: the exact sequence of files a
  new contributor should read. State near the top that long-form lives in `docs/` and
  this page is the operational summary for someone reading the code.
- **`design-decisions.md`** — thematic, NOT numbered ADRs. Each decision:
  **Decision (bold) → Why → How → Trade-offs**, justified by a concrete incident. End
  the file with two sections: **"What we are explicitly NOT doing (yet)"** and a
  **"Mistakes-to-avoid checklist"** (checkboxes phrased as "Don't …").
- **Operational topics** — one file each: `deploy.md`, `install.md`, `cicd.md`, etc.
- **Research / prior-art** (only when reimplementing or competing with something):
  `research-<thing>.md` + `issues-<thing>.md` — the receipts behind your decisions.
- **Roadmap** — versioned (`vX.Y-roadmap.md`) beats scattered issues.

> [!NOTE]
> Akita does NOT use numbered `adr/0001-*.md`, a `CONTRIBUTING.md` (solo projects),
> mermaid, or a TOC. Consolidate decisions into one thematic `design-decisions.md`.

## Tone & language

- Technical, matter-of-fact, imperative in instructions ("Run X", "Set Y").
- Pick ONE language and stay monolingual in the docs (Akita writes code/docs in English
  even though his blog is bilingual). Match the project's existing docs unless the user
  says otherwise.
- Rationale segregated: README stays operational; the "why" goes to `docs/`.

## Visuals

- ASCII box-and-arrow diagrams (` ┌─┐ │ ▼ ► `). Keep them narrow enough to not wrap.
- Tables for any field/flag/option/matrix.
- Static screenshots (PNG) for UI projects; light/dark logo variants in `docs/`. GIFs
  rarely.
- GitHub callouts (`> [!NOTE]` / `> [!TIP]` / `> [!WARNING]`) optionally, for the one
  or two things a reader must not miss. Don't overuse.

## Checklist before shipping docs

- [ ] README opens with `# name` + a one-sentence tagline, no preamble.
- [ ] Sections ordered by what the reader wants first (right archetype).
- [ ] At least one ASCII data-flow diagram (no mermaid).
- [ ] Config/flags/env as tables; a support matrix if multi-platform.
- [ ] A `Security` section with an explicit "what it does NOT protect".
- [ ] ≤3 badges; `License` is the last H2.
- [ ] `docs/ARCHITECTURE.md` exists and ends with a "Reading order".
- [ ] `docs/design-decisions.md` is thematic (Decision→Why→How→Trade-offs) and ends
      with "NOT doing" + a "Mistakes-to-avoid" checklist.
- [ ] Every non-obvious decision cites the concrete bug/incident that forced it.
- [ ] Clean headings (no decorative emoji), no TOC, monolingual.

## Reference

Models studied: [ai-memory](https://github.com/akitaonrails/ai-memory) (README +
`docs/ARCHITECTURE.md` + `docs/design-decisions.md`), [frank_fbi](https://github.com/akitaonrails/frank_fbi)
(pipeline-app README), [ai-jail](https://github.com/akitaonrails/ai-jail) &
[ai-usagebar](https://github.com/akitaonrails/ai-usagebar) (CLI-tool READMEs).
