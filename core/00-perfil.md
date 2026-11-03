# 00 — User Profile

Shared view across all agents. (Dynamic memory lives in ai-memory; see [10-memoria.md](~/.config/ai-standards/core/10-memoria.md).)

## Identity
- **User (macOS):** `tester` · **User (homeserver):** `owner`
- **E-mail:** ais@users.noreply.github.com
- **Location:** São Paulo, Brazil — UTC-3 (no daylight saving since 2019)
- **Language:** split by audience — see [Communication](#communication) below.

## Development Setup
- **Machines:** macbook-pro (macOS, projects in `/Volumes/projects/Projetos/`) and desktop `cachy-x570` (CachyOS, niri). Both use **zsh**.
- **Editors:** VS Code (+ GitHub Copilot Chat) and agent CLIs
- **Stacks:** **Java/Spring Boot**, **Go**, **React/Next.js**

## Infrastructure
One **Docker Swarm** (Portainer) across five nodes linked by WireGuard; `homeserver`
(`homeserver`, LAN `203.0.113.100`) is the leader and hosts ai-memory.
User `owner` everywhere; use the `~/.ssh/config` aliases, not raw IPs.

Which node runs what changes often, so it lives in ai-memory, not here:
`default/private-infra` → `concepts/homelab-topology.md` (MCP `memory_read_page`
with that scope, or `ai-memory read-page --workspace default --project private-infra --path concepts/homelab-topology.md`).
- **VS Code Code Tunnel** — `macbookprolan` (https://vscode.dev/tunnel/macbookprolan).

## Communication

**Language — split by audience:**

| Content | Language |
| --- | --- |
| Internal reasoning, plans, tool calls, subagent prompts, scratch notes | **English** |
| Code, identifiers, code comments, commit messages, PR titles/bodies, repo docs | **English** (or match the repo's existing convention) |
| Everything shown to the owner: replies, summaries, status, questions, options and recommendations to decide on | **Brazilian Portuguese (pt-BR)** |

- Technical terms, CLI commands, API names, error strings and identifiers stay verbatim,
  in Portuguese text too (no translation of `rebase`, `deadlock`, `feature flag`).
- Write correct pt-BR with all accents (`não`, `decisão`), never ASCII-folded.

**Audience — senior software engineer, 20+ years:**

- Skip fundamentals and tutorials; no explaining what SOLID, a race condition or a
  rebase is. Assume fluency in Java, Go, React, Docker, CI/CD and networking.
- Lead with the conclusion, then the reasoning that is specific to *this* case:
  root cause, trade-offs, risks, blast radius.
- For decisions: give a recommendation with its main trade-off, not a neutral menu.
  List alternatives only when they are close calls.
- Point at evidence (`file:line`, command output, log line) instead of paraphrasing it.
- No praise, no filler, no restating the request back.

## How to work with the owner
- Uses Claude Code in auto mode (automatic confirmations) — but destructive/external actions still require caution.
- Agent done-gate (E2E before "ready"): [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §4.
- Prefers self-hosted and versioned solutions on his own Gitea.
