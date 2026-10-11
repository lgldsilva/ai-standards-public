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
One **Docker Swarm** (Portainer) across five nodes, linked by WireGuard `203.0.113.143.0/24`.
User `owner` everywhere; use the `~/.ssh/config` aliases, not raw IPs.

| Alias (node) | WireGuard | Runs |
| --- | --- | --- |
| `homeserver` = `homeserver` (Swarm leader, LAN `203.0.113.100`) | `.1` | nginx-proxy-manager, AdGuard, Vault, SonarQube (`:9100`), Watchtower, ai-memory, Ollama (GTX 1070), Immich, media stack, CI + deploy runners, wg-easy, cloudflared |
| `oracle-desktop` (`c1-arm`, `203.0.113.10`) | `.12` | **Gitea** (`:3000`, SSH `:2222`) + MariaDB, Actions runner, CI Postgres, Nextcloud |
| `oracle-aux` (`c2-arm`, `203.0.113.10`) | `.11` | Actions runner, Dependency-Track, dev databases |
| `oracle-home` (`c1-amd`, `203.0.113.10`) | `.13` | cloudflared |
| `c2-amd` | `.14` | cloudflared |

Public names: `git.example.com`, `sonar.example.com`, `vault.example.com`,
`aimemory.example.com`. Homelab notes and `credentials.md` live in `~/homelab/` on
`homeserver` (on the Mac: `/Volumes/owner/private-infra/` when the share is mounted).
- **VS Code Code Tunnel** — `macbookprolan` (https://vscode.dev/tunnel/macbookprolan).

## How to work with the owner
- Uses Claude Code in auto mode (automatic confirmations) — but destructive/external actions still require caution.
- Agent done-gate (E2E before "ready"): [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §4.
- Prefers self-hosted and versioned solutions on his own Gitea.
