# 00 — Perfil do Usuário

Visão compartilhada por todos os agentes. (A memória dinâmica fica no ai-memory; veja [10-memoria.md](~/.config/ai-standards/core/10-memoria.md).)

## Identidade
- **Usuário (macOS):** `tester` · **Usuário (homeserver):** `owner`
- **E-mail:** ais@users.noreply.github.com
- **Localização:** São Paulo, Brasil — UTC-3 (sem horário de verão desde 2019)
- **Idioma:** **Português brasileiro** em todas as interações, explicações e comentários. Termos técnicos e identificadores de código permanecem no original.

## Setup de desenvolvimento
- **Máquina principal:** macbook-pro (macOS) · shell **zsh** + Powerlevel10k · terminal **Alacritty**
- **Editores:** VS Code (+ GitHub Copilot Chat) e os CLIs de agente
- **Volume de projetos:** `/Volumes/projects/Projetos/`
- **Stacks:** **Java/Spring Boot**, **Go**, **React/Next.js**

## Infraestrutura
- **homeserver** — `203.0.113.100` (LAN), usuário `owner`. Docker/Portainer, Gitea (`gitea.homeserver.lan`), ai-memory (`aimemory.homeserver.lan`), Ollama (`:11434`).
- **Oracle Cloud** — `203.0.113.10` (usuário `ubuntu`).
- **VS Code Code Tunnel** — `macbookprolan` (https://vscode.dev/tunnel/macbookprolan).

## Como trabalhar com o the owner
- Usa Claude Code em modo auto (confirmações automáticas) — mas ações destrutivas/externas ainda exigem cautela.
- **Testar antes de entregar**: sempre validar E2E (build, testes, `curl`, logs) antes de declarar pronto ou pedir teste manual. Veja [50-testes.md](~/.config/ai-standards/core/50-testes.md).
- Prefere soluções auto-hospedadas e versionadas no Gitea próprio.
