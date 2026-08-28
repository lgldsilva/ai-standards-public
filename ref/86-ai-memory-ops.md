# 86 — ai-memory operations (homelab)

Operator and setup reference for the owner's ai-memory deployment. Agent **behavior**
rules live in [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md);
this page is for install, health, and hygiene.

## 1. Topology

| Piece | Value |
|---|---|
| Server | Docker on `homeserver` (`203.0.113.100`), container `ai-memory` |
| Public MCP / web | `https://aimemory.example.com` (TLS via reverse proxy, cert valid externally) |
| Direct HTTP API | `http://aimemory.example.com:49374` — **server loopback only**; NOT reachable from LAN clients (verified 2026-08). Remote clients use the https URL. |
| Data volume | Docker volume `ai-memory-data` → `/data` |
| Deploy dir (host) | `~/deploy/ai-memory` as user `owner` |
| LLM | Ollama on the same host (`AI_MEMORY_LLM_PROVIDER=openai-compat`) |
| Embeddings | `mxbai-embed-large:latest` via Ollama OpenAI-compat endpoint |
| Auth | Bearer token in `~/.local/share/ai-memory/hook.env` (Mac) and container env |

**CLI vs MCP URL:** remote clients (Mac, desktop) point the CLI at
`AI_MEMORY_SERVER_URL=https://aimemory.example.com` — the macOS
Rust binary trusts the dev CA from the system keychain (no `SSL_CERT_FILE`
needed; do NOT export `SSL_CERT_FILE` globally, it breaks other tools). The
`http://…:49374` URL only works from the server itself. MCP clients keep
`https://aimemory.example.com/mcp`; Node-based agents (pi) need
`NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/development-ca.crt`.

## 2. Shell env (Mac)

Keep the token **only** in `hook.env` (mode `600`); source it from the shell:

```bash
# ~/.zshrc (or a sourced fragment)
if [ -f "$HOME/.local/share/ai-memory/hook.env" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.local/share/ai-memory/hook.env"
fi
export AI_MEMORY_SERVER_URL="${AI_MEMORY_SERVER_URL:-https://aimemory.example.com}"
export NODE_EXTRA_CA_CERTS="${NODE_EXTRA_CA_CERTS:-/usr/local/share/ca-certificates/development-ca.crt}"
# AI_MEMORY_AUTH_TOKEN comes from hook.env
# AI_MEMORY_HOOK_URL stays https://aimemory.example.com for lifecycle hooks
```

Sanity check:

```bash
ai-memory --version          # should match server major/minor when practical
ai-memory status --json      # providers.llm.status should be ok when Ollama is healthy
```

CLI and server versions should stay close (server image `akitaonrails/ai-memory:latest`
on the Pi; Mac binary under `~/.local/bin/ai-memory` from GitHub releases).

## 3. Install / refresh wiring

Run on the **Mac** (client of the homelab server), with env vars set:

```bash
# MCP (per client)
ai-memory install-mcp --client claude-code --apply \
  --server-url "https://aimemory.example.com/mcp" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN"
ai-memory install-mcp --client grok --apply \
  --server-url "https://aimemory.example.com/mcp" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN"
ai-memory install-mcp --client opencode --apply \
  --server-url "https://aimemory.example.com/mcp" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN"
```

**pi does NOT support `install-mcp`** ("Pi has no native mcp.json; refusing to
write MCP config"). For pi, `install-hooks --agent pi --apply` generates a
single bridge extension (`~/.pi/agent/extensions/ai-memory-pi.ts`) that
provides BOTH lifecycle capture and the MCP tools. ⚠️ On upgrade from the old
generation the installer removes `ai-memory.ts` but leaves the
`~/.pi/agent/extensions/ai-memory/` directory behind; pi auto-loads
`extensions/*/index.ts`, so delete that orphan manually or capture runs twice.
Also drop any legacy `ai-memory` entry from `~/.pi/agent/mcp.json` after
upgrading (the bridge supersedes it).

```bash

# Lifecycle hooks — prefer first-party agent names; bake repo-root project strategy
ai-memory install-hooks --agent claude-code --apply \
  --server-url "https://aimemory.example.com" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN" \
  --project-strategy repo-root
ai-memory install-hooks --agent grok --apply \
  --server-url "https://aimemory.example.com" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN" \
  --project-strategy repo-root
ai-memory install-hooks --agent opencode --apply \
  --server-url "https://aimemory.example.com" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN" \
  --project-strategy repo-root
ai-memory install-hooks --agent pi --apply \
  --server-url "https://aimemory.example.com" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN" \
  --project-strategy repo-root

# Managed routing skills (proactive tool use) — global
ai-memory install-skills --scope global --agent both
ai-memory install-skills --scope global --agent grok
```

Notes:

- **Grok** does not inject SessionStart stdout. Capture works; handoff *injection*
  does not. Agents must call `memory_handoff_accept` (see core/10-memoria).
- Prefer native `ai-memory hook` installs over legacy `.sh` bundles so
  `[capture] ignore_paths` is enforced.
- Do **not** leave bearer tokens inline in hook JSON; use `hook.env` or env expansion.
- On the Pi, managed skills may already live under `~/.agents/skills/ai-memory-*`
  for the `owner` user — keep Mac and Pi refreshed after CLI upgrades.

## 4. Markers (`.ai-memory.toml`)

Default without markers: `workspace=default`, `project=basename(cwd)` — which
turns `$HOME` into a noisy project and splits worktrees.

Recommended layout:

```toml
# /Volumes/projects/Projetos/.ai-memory.toml
workspace = "projetos"
project_strategy = "repo-root"

# ~/.config/.ai-memory.toml  (ai-standards, dotfiles, etc.)
workspace = "config"
project_strategy = "repo-root"

# Optional per noisy multi-agent repo
# drop_subagent_captures = "true"
# [briefing]
# inject_on_session_start = "true"
# max_chars = 4000

# Optional private path exclusion (native hooks / generated plugins only)
# [capture]
# ignore_paths = ["private/**", "secrets/**"]
```

After introducing markers, rename/move legacy projects with
`ai-memory rename-project` / `move-project` (see upstream `docs/lifecycle-ops.md`).
Always `ai-memory backup` first.

## 5. LLM health (Ollama on the Pi)

ai-memory consolidation, `memory_explore`, contradiction lint, and
`memory_auto_improve` need a healthy LLM provider.

Typical container env (illustrative):

```text
AI_MEMORY_LLM_PROVIDER=openai-compat
AI_MEMORY_LLM_BASE_URL=http://203.0.113.100:11434/v1
AI_MEMORY_LLM_MODEL=qwen3:8b-16k   # or a smaller stable model if 8B OOMs
AI_MEMORY_LLM_COMPAT_STRICT=true
AI_MEMORY_EMBEDDING_PROVIDER=openai
AI_MEMORY_EMBEDDING_BASE_URL=http://203.0.113.100:11434/v1
AI_MEMORY_EMBEDDING_MODEL=mxbai-embed-large:latest
```

When `status.providers.llm.status` is `error` (model runner stopped / connection
refused on an ephemeral port):

```bash
ssh homeserver '
  free -h
  docker restart ollama
  # smoke a small model first, then the configured one
  curl -sS -m 60 http://127.0.0.1:11434/api/generate \
    -d "{\"model\":\"llama3.2:3b\",\"prompt\":\"OK\",\"stream\":false,\"options\":{\"num_predict\":4}}"
'
# from Mac with env set:
ai-memory llm-test --provider openai-compat \
  --model qwen3:8b-16k \
  --base-url http://203.0.113.100:11434/v1 \
  --prompt ping
```

If 8B models keep dying under concurrent load on the Pi, switch
`AI_MEMORY_LLM_MODEL` to a lighter local model (e.g. `llama3.2:3b` or
`gemma3:4b`) for reliability; consolidation quality beats an always-error
provider. Re-check with `ai-memory status --json`.

Embeddings can stay healthy while LLM is down — hybrid search still works;
learning loops do not.


## 5b. LLM provider switch (A/B/C) — don't memorize

**You do not need to remember the env vars.** Use the script:

| Where | Command |
|---|---|
| Mac | `aimem-llm` (SSH wrapper in `~/.local/bin`) |
| Pi | `aimem-llm` or `~/deploy/ai-memory/switch-llm.sh` |
| Source of truth | [scripts/ai-memory-switch-llm.sh](~/.config/ai-standards/scripts/ai-memory-switch-llm.sh) |

| | Provider | Default model |
|---|---|---|
| **A** | Ollama **local** | `llama3.2:3b` @ `http://203.0.113.100:11434/v1` |
| **B** | Ollama **Cloud** | `gemma4:31b` @ `https://ollama.com/v1` |
| **C** | **Google** Gemini free | `gemini-2.5-flash` |

```bash
aimem-llm                 # status (who is active)
aimem-llm a               # local
aimem-llm b               # ollama cloud (current production default)
aimem-llm c               # google (refuses if 429 spend cap)
aimem-llm probe-gemini
aimem-llm wait-c          # poll until Google free, then apply C
aimem-llm wait-c --interval 300 --timeout 0
```

On-disk cheat sheet (Pi): `~/deploy/ai-memory/LLM-PROVIDERS.md`.

Keys stay in `~/deploy/ai-memory/.env` (`OLLAMA_CLOUD_API_KEY`, `GEMINI_API_KEY`) so A↔B↔C does not require re-pasting secrets. Each switch backups `.env.bak.switch-<profile>-<ts>` and runs `docker compose up -d --force-recreate` + `llm-test` smoke.

## 6. Hygiene cadence

| Cadence | Action |
|---|---|
| Weekly | Open `https://aimemory.example.com/web` (Basic auth: empty user, token as password) |
| Weekly | `ai-memory auto-improve-report --days 14` |
| Weekly | `ai-memory pending-writes list` (if `require_approval` or failed applies) |
| Weekly | `ai-memory curator` (report-only) |
| As needed | `ai-memory lint` / `memory_lint`; promote `_rules/` → ai-standards when normative |
| As needed | `ai-memory forget-sweep --dry-run` then real sweep for cold episodic pages |
| Before destructive ops | `ai-memory backup --output-path ~/backups/ai-memory-$(date +%Y%m%d).tar.gz` |
| After CLI upgrades | Re-run `install-hooks` / `install-skills` |

Noise sources to avoid:

- Sessions under bare `$HOME` without a marker (`tester` project)
- Smoke prompts ("teste") left as durable signal — let sweep/curator age them out
- Stale open handoffs (cancel mistaken ones; don't pile them up)

## 7. Codex / agents without true SessionEnd

Codex `Stop` is not SessionEnd. When a Codex session must produce a final
summary / handoff / auto-improve eligibility:

```bash
ai-memory finalize-session
# or: ai-memory finalize-session --all
```

## 8. Bootstrap mid-project

When adopting ai-memory on a mature repo:

```bash
cd /path/to/repo
ai-memory bootstrap --dry-run
ai-memory bootstrap
```

Requires a healthy LLM. Review generated pages; wiki is git-versioned on the
server for rollback.

## 9. Related

- Agent protocol: [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md)
- ZCode MCP stream issue: [ref/85-aimemory-zcode-mcp.md](~/.config/ai-standards/ref/85-aimemory-zcode-mcp.md)
- Upstream: <https://github.com/akitaonrails/ai-memory/tree/main/docs>
