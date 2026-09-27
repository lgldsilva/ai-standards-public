# 00 — User Profile

Shared view across all agents. (Dynamic memory lives in ai-memory; see [10-memoria.md](~/.config/ai-standards/core/10-memoria.md).)

## Identity
- **User (macOS):** `tester` · **User (homeserver):** `owner`
- **E-mail:** ais@users.noreply.github.com
- **Location:** São Paulo, Brazil — UTC-3 (no daylight saving since 2019)
- **Language:** **English** — technical terms and identifiers stay in the original.

## Development Setup
- **Main machine:** macbook-pro (macOS) · shell **zsh** + Powerlevel10k · terminal **Alacritty**
- **Editors:** VS Code (+ GitHub Copilot Chat) and agent CLIs
- **Project volume:** `/Volumes/projects/Projetos/`
- **Stacks:** **Java/Spring Boot**, **Go**, **React/Next.js**

## Infrastructure
- **homeserver** — `203.0.113.100` (LAN), user `owner`. Docker/Portainer, Gitea (`git.example.com`), ai-memory (`aimemory.example.com`), Ollama (`:11434`).
- **Oracle Cloud** — `oracle-desktop` `203.0.113.10`, `oracle-aux` `203.0.113.10`, `oracle-home` `203.0.113.10` (user `owner`). Use the `~/.ssh/config` aliases, not raw IPs.
- **VS Code Code Tunnel** — `macbookprolan` (https://vscode.dev/tunnel/macbookprolan).

## How to work with the owner
- Uses Claude Code in auto mode (automatic confirmations) — but destructive/external actions still require caution.
- Agent done-gate (E2E before "ready"): [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §4.
- Prefers self-hosted and versioned solutions on his own Gitea.
