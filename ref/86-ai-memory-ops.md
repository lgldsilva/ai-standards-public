# 86 — ai-memory operations

Deployment-specific ai-memory content (server topology, URLs, deploy dirs,
hygiene runbook) lives in the **private overlay** of each installation — not in
this public repo. See your overlay's `docs/86-ai-memory-ops.md`.

This public page covers only what is universal to any ai-memory deployment:

- **Agent behavior** (which tool to call, when) is routed by ai-memory's own
  managed skills (`ai-memory-*`), not by this page.
- `AGENTS.md` must not carry an `ai-memory:start` managed block: the MCP
  server's own routing handles session-start context. `bin/sync-agents.sh
  --check` flags a managed block if one appears (see §"Instructions sync" in
  the README and the check itself).
- Configure the server URL via `AI_MEMORY_SERVER_URL` in the **machine's** env
  (rc file or `standards.env`), never committed; the TLS trust model is the
  system trust store (no `SSL_CERT_FILE` exports, no `-k`/verify-disabled).
- Tokens live in `~/.local/share/ai-memory/hook.env` (mode `600`), sourced by
  the shell — never on argv, never in shared files.
