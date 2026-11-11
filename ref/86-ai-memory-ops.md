# 86 — ai-memory operations (homelab)

Operator and setup reference for the owner's ai-memory deployment. Agent **behavior**
rules live in [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md);
this page is for install, health, and hygiene.

## 1. Topology

| Piece | Value |
|---|---|
| Server | Docker on `homeserver` (`203.0.113.100`), container `ai-memory`, image pinned in `~/deploy/ai-memory/docker-compose.yml` (`.env` does not set `AI_MEMORY_IMAGE`; bump deliberately, never `:latest`). Current version, rollback backups and checksums: ai-memory `default/private-infra` → `notes/ai-memory-deployment-history.md` |
| Public MCP / web | `https://aimemory.example.com` (TLS via reverse proxy, cert valid externally) |
| Direct HTTP API | `http://aimemory.example.com:49374` — **server loopback only**; NOT reachable from LAN clients (verified 2026-08). Remote clients use the https URL. |
| Data volume | Docker volume `ai-memory-data` → `/data` (OKF v0.2 wiki, SQLite db, `backups/`) |
| Deploy dir (host) | `~/deploy/ai-memory` as user `owner` |
| LLM | Ollama on the same host (`AI_MEMORY_LLM_PROVIDER=openai-compat`) |
| Embeddings | `mxbai-embed-large:latest` via Ollama OpenAI-compat endpoint (1024d). 2.0 defaults to a local embedding provider upstream, but installs with a configured provider keep it — no change needed here |
| Auth | MCP/CLI: bearer token in `~/.local/share/ai-memory/hook.env` (Mac) and container env. Native 2.0 hooks: `Authorization` header in `<data-dir>/auth-header` (written by `install-hooks`), read by `ai-memory hook` — no token on the hook command line |

**CLI vs MCP URL:** remote clients (Mac, desktop) point the CLI at
`AI_MEMORY_SERVER_URL=https://aimemory.example.com` — the macOS
Rust binary uses the system trust store (no `SSL_CERT_FILE` needed; do NOT
export `SSL_CERT_FILE` globally, it breaks other tools). The
`http://…:49374` URL only works from the server itself. MCP clients keep
`https://aimemory.example.com/mcp`. No agent needs a
`NODE_EXTRA_CA_CERTS` any more: the internal hosts serve Let's Encrypt, which the
system trust store already covers (measured 2026-09-01 with `curl` →
`ssl_verify_result=0` and `node fetch` with the variable unset). The self-signed
`_Development CA` is gone; if a private CA ever comes back, export the var in the
**machine's** rc (never in a shared file), guarded by `[ -r ]` — see
`dotfiles-scripts/shell/ca-trust.sh`.

## 2. Shell env (Mac)

Keep the token **only** in `hook.env` (mode `600`); source it from the shell:

```bash
# ~/.zshrc (or a sourced fragment)
if [ -f "$HOME/.local/share/ai-memory/hook.env" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.local/share/ai-memory/hook.env"
fi
export AI_MEMORY_SERVER_URL="${AI_MEMORY_SERVER_URL:-https://aimemory.example.com}"
# No NODE_EXTRA_CA_CERTS: Let's Encrypt is in the system store. (If a private CA
# is ever needed again, set it per machine with a readability guard:
#   [ -r "$HOME/.config/ca/dev-ca.crt" ] \
#     && export NODE_EXTRA_CA_CERTS="$HOME/.config/ca/dev-ca.crt"
# AI_MEMORY_AUTH_TOKEN comes from hook.env
# AI_MEMORY_HOOK_URL stays https://aimemory.example.com for lifecycle hooks
```

Sanity check:

```bash
ai-memory --version          # 3.3.x — keep the client on the same release as the server
ai-memory status --json      # providers.llm.status should be ok when the LLM is healthy
```

`ai-memory status` (2.0) also reports: embedding coverage
(`derived.latest_pages_missing_embeddings`, `embedding_triples` per provider/model/dim),
OKF typed-link counters, the write-queue backpressure (`spool.pending`, `spool.retries_total`),
and ingest counters (`ingest.accepted`, `dropped_by_policy`, `shed_saturated`,
`shed_rate_limited`).

Keep CLI and server on the same release. Current versions per host live in
ai-memory `default/private-infra` → `notes/ai-memory-deployment-history.md`.
Re-apply generated hooks, plugins, and global skills after any upgrade, even
inside the same major (§3b).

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
ai-memory install-mcp --client zcode --apply \
  --server-url "https://aimemory.example.com/mcp" \
  --auth-token "$AI_MEMORY_AUTH_TOKEN"
```

**`install-mcp` refuses pi** ("Pi has no native mcp.json; refusing to write MCP
config"). That message is stale: pi 1.3.0 reads `~/.pi/agent/mcp.json` natively
(`pi mcp add|list|login`). The bridge below is still the supported ai-memory path
for pi. For pi, `install-hooks --agent pi --apply` generates a
single bridge extension (`~/.pi/agent/extensions/ai-memory-pi.ts`) that
provides BOTH lifecycle capture and the MCP tools. ⚠️ On upgrade from the old
generation the installer removes `ai-memory.ts` but leaves the
`~/.pi/agent/extensions/ai-memory/` directory behind; pi auto-loads
`extensions/*/index.ts`, so delete that orphan manually or capture runs twice.
Also drop any legacy `ai-memory` entry from `~/.pi/agent/mcp.json` after
upgrading (the bridge supersedes it).

```bash

# Lifecycle hooks — prefer first-party agent names; bake repo-root project strategy.
# 2.0 native format: install-hooks writes the bearer credential to <data-dir>/auth-header
# (e.g. ~/.local/share/ai-memory/auth-header), and the installed commands call
# `ai-memory hook --event ... --server-url ...` with NO --auth-token on the command line.
# Re-apply install-hooks after an upgrade even inside the same major (idempotent;
# preserves the baked --project-strategy). Do not pass --auth-token.
ai-memory install-hooks --agent claude-code --apply \
  --server-url "https://aimemory.example.com" \
  --project-strategy repo-root
ai-memory install-hooks --agent grok --apply \
  --server-url "https://aimemory.example.com" \
  --project-strategy repo-root
ai-memory install-hooks --agent opencode --apply \
  --server-url "https://aimemory.example.com" \
  --project-strategy repo-root
ai-memory install-hooks --agent pi --apply \
  --server-url "https://aimemory.example.com" \
  --project-strategy repo-root
ai-memory install-hooks --agent zcode --apply \
  --server-url "https://aimemory.example.com" \
  --project-strategy repo-root

# Managed routing skills (proactive tool use) — global
ai-memory install-skills --scope global --agent both
ai-memory install-skills --scope global --agent grok
```

Notes:

- **Grok** does not inject SessionStart stdout. Capture works; handoff *injection*
  does not. Agents must call `memory_handoff_accept` (see core/10-memoria).
  The same limitation applies to Zero and Pool; ZCode and Devin do inject.
- **Pool and ZCode have no true SessionEnd** — close their sessions with
  `ai-memory finalize-session --agent pool` / `--agent zcode` (§7).
- Prefer native `ai-memory hook` installs over legacy `.sh` bundles so
  `[capture] ignore_paths` is enforced.
- 2.0 keeps the bearer token **out** of hook JSON: `install-hooks` writes
  `<data-dir>/auth-header` (mode 600). Keep using `hook.env` for the MCP/CLI token.
- Generated **TypeScript integrations** (OpenCode, OMP, Pi, OpenClaw) spool
  lifecycle events offline under `<data-dir>/hook-spool/` when the server is
  unreachable and drain them later — capture survives outages; no manual replay.
- Multi-user attribution (2.0): server-side `ai-memory user add-human <name>` +
  `ai-memory api-key add --username <name> --label <purpose>`; client-side
  `install-hooks --as-user <name> --auth-token <aim_key>` stamps the operator.
- On the Pi, managed skills may already live under `~/.agents/skills/ai-memory-*`
  for the `owner` user — keep Mac and Pi refreshed after CLI upgrades.

## 3b. Upgrade checklist

1. `ai-memory backup` (or the off-volume tarball of the data volume) and record
   size + sha256 in the history page below.
2. Pause the `check-aimemory-llm` cron: it force-recreates the container.
3. Pin the new image tag in `docker-compose.yml`; never drift on `:latest`.
   Majors may run forward-only migrations: keep the previous image and backup
   for rollback into a **new** volume.
4. `ai-memory upgrade` on each client refreshes the binary and staged hooks only.
   Re-run `install-hooks --agent <X> --apply`, `install-mcp` and
   `install-skills` for every agent, even inside the same major.
   Run `ai-memory install-instructions` **only inside individual project repos**
   that want the snippet — **never** in `~` (creates a duplicate `~/AGENTS.md`)
   nor in `~/.config/ai-standards` (the global `AGENTS.md` keeps a short summary
   pointing to `core/10-memoria.md` instead of the managed block).
5. Verify `ai-memory status --json` (providers ok, spool draining,
   0 pages missing embeddings), `docker exec ai-memory ai-memory llm-test --server`,
   and that a SessionStart handoff still injects on Claude Code.
6. Codex: run `/hooks` once per machine and trust the refreshed hooks.
   Restart agents that load plugins/extensions (OpenCode, Pi, OMP, Muse).
7. Re-enable the cron and append what happened to the history page.

What changed in each upgrade (2.0 OKF migration, 3.0, 3.3.0, per-host wiring,
rollback archives): ai-memory `default/private-infra` →
`notes/ai-memory-deployment-history.md`. Agents without MCP:
`ai-memory read-page --workspace default --project private-infra --path notes/ai-memory-deployment-history.md`.

## 4. Markers (`.ai-memory.toml`) and scope

Default without markers: `workspace=default`, `project` from the repo remote
(`repo-root` strategy baked into the hooks), else `basename(cwd)` — bare `$HOME`
becomes the noisy `tester` project.

Keep every project in `workspace = "default"`. The former `projetos` and
`config` workspace markers were removed: they duplicated `default` projects
under the same name (21 collisions in `audit-contamination`, 2026-11-03).
Use a marker only for per-repo options:

```toml
# Optional per noisy multi-agent repo
# drop_subagent_captures = "true"
# [briefing]
# inject_on_session_start = "true"
# max_chars = 4000

# Optional private path exclusion (native hooks / generated plugins only)
# [capture]
# ignore_paths = ["private/**", "secrets/**"]
```

MCP scope: on the Mac, Claude Code MCP calls without scope resolve by
`shared_slot` (the server's last active project), so pass `workspace` +
`project` explicitly on every project-scoped call (see `core/10-memoria.md`).

Moving data between projects: `ai-memory merge-project` (same workspace,
lossless, dry-run without `--confirm`), `move-project`, `move-session`
(dry-run without `--confirm`). `ai-memory audit-contamination` is read-only,
but its cwd resolver is unreliable (gotcha
`gotchas/ai-memory-mcp-shared-slot-misroutes-writes.md` in `private-infra`):
never feed it to `reorg` or batch `move-session`. Always `ai-memory backup` first.

## 5. LLM health (Ollama on the Pi)

ai-memory consolidation, `memory_explore`, contradiction lint, and
`memory_auto_improve` need a healthy LLM provider.

Typical container env (illustrative):

```text
AI_MEMORY_LLM_PROVIDER=openai-compat
AI_MEMORY_LLM_BASE_URL=http://203.0.113.100:11434/v1
AI_MEMORY_LLM_MODEL=lfm2.5:8b            # or a lighter model (granite4.2:3b) if it OOMs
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
    -d "{\"model\":\"granite4.2:3b\",\"prompt\":\"OK\",\"stream\":false,\"options\":{\"num_predict\":4}}"
'
# from Mac with env set:
ai-memory llm-test --provider openai-compat \
  --model lfm2.5:8b \
  --base-url http://203.0.113.100:11434/v1 \
  --prompt ping
```

If 8B models keep dying under concurrent load on the Pi, switch
`AI_MEMORY_LLM_MODEL` to a lighter local model (e.g. `granite4.2:3b` or
`qwen3.5:4b`) for reliability; consolidation quality beats an always-error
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
| **A** | Ollama **local** | `lfm2.5:8b` @ `http://203.0.113.100:11434/v1` |
| **B** | Ollama **Cloud** | `gemma4:31b` @ `https://ollama.com/v1` |
| **C** | **Google** Gemini free | `gemini-2.5-flash-lite` |

```bash
aimem-llm                 # status (who is active)
aimem-llm a               # local
aimem-llm b               # ollama cloud
aimem-llm c               # google gemini free (current production since 2026-11-11; 3.5-flash-lite bills even free models — stay on 2.5)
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
| Weekly | `ai-memory status --json` → if `derived.latest_pages_missing_embeddings` > 0, run `ai-memory embed` |
| As needed | `ai-memory lint` / `memory_lint`; promote `_rules/` → ai-standards when normative |
| As needed | `ai-memory forget-sweep --dry-run` then real sweep for cold episodic pages |
| As needed | `ai-memory audit-contamination` (before/after marker or project moves) |
| Before destructive ops | `ai-memory backup --output-path ~/backups/ai-memory-$(date +%Y%m%d).tar.gz` |
| After CLI upgrades | Re-run `install-hooks --agent <X> --apply` / `install-skills`; after majors also `install-instructions` in project repos only (see §3b) |

Noise sources to avoid:

- Sessions under bare `$HOME` without a marker (`tester` project)
- Smoke prompts ("teste") left as durable signal — let sweep/curator age them out
- Stale open handoffs (cancel mistaken ones; don't pile them up)

## 7. Agents without true SessionEnd (Codex / ZCode / Pool / Antigravity)

Codex `Stop` is not SessionEnd. ZCode fires `Stop` at the end of every turn and has
no `SessionEnd`; Pool likewise. When such a session must produce a final
summary / handoff / auto-improve eligibility:

```bash
ai-memory finalize-session                 # defaults to codex
ai-memory finalize-session --agent zcode
ai-memory finalize-session --agent pool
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
- Upstream: <https://github.com/akitaonrails/ai-memory/tree/main/docs>
