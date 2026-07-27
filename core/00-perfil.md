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
- **homeserver** — `203.0.113.100` (LAN), user `owner`. Docker/Portainer, Gitea (`git.example.com`), ai-memory (`aimemory.example.com`), Ollama (`:11434`). Services live under `*.example.com`; the legacy `*.homeserver.lan` names still resolve, but new code must use the current domain.
- **Oracle Cloud** — `203.0.113.10` (user `ubuntu`).
- **VS Code Code Tunnel** — `macbookprolan` (https://vscode.dev/tunnel/macbookprolan).

## How to work with the owner
- Uses Claude Code in auto mode (automatic confirmations) — but destructive/external actions still require caution.
- **Test before delivering**: always validate E2E (build, tests, `curl`, logs) before declaring ready or asking for manual testing. See [50-testes.md](~/.config/ai-standards/core/50-testes.md).
- Prefers self-hosted and versioned solutions on his own Gitea.
