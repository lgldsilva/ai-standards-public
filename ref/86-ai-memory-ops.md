# 86 — ai-memory operations (homelab)

Operator and setup reference for the owner's ai-memory deployment. Agent **behavior**
rules live in [core/10-memoria.md](~/.config/ai-standards/core/10-memoria.md);
this page is for install, health, and hygiene.

## 1. Topology

| Piece | Value |
|---|---|
| Server | Docker on `homeserver` (`203.0.113.100`), container `ai-memory`, image `akitaonrails/ai-memory:3.3.0` (pinned in `~/deploy/ai-memory/docker-compose.yml`; `.env` does not set `AI_MEMORY_IMAGE`; bump deliberately, never `:latest`). Upgrade 2026-10-30. Off-volume backup `~/deploy/ai-memory/backups/ai-memory-pre-3.3.0-20261030.tar.gz` (1045223678 bytes, sha256 `61479ce9c5cd5d66b41ac11f4fb4a58455588f7c075e6e08de9134fa53350e7b`). The pre-3.0 archive `~/deploy/ai-memory/backups/ai-memory-pre-3.0-20261015-013057.tar.gz` stays; it restores 2.6, not 3.0 |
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

CLI and server versions should stay close (pinned server image
`akitaonrails/ai-memory:3.3.0` on homeserver; Mac and homeserver binaries under
`~/.local/bin/ai-memory` from GitHub releases, both 3.3.0 as of 2026-10-30).
Re-apply generated hooks, plugins, and global skills after an upgrade even
when the major did not change — the 3.0 → 3.3 jump still needed a full
re-apply. See §3d.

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

## 3b. v2.0 upgrade — OKF migration & new commands

The 2.0 migration to **OKF v0.2** is **backup-gated**: on the first 2.0 boot the
server migrates the store and snapshots the pre-migration data to
`/data/backups/ai-memory-backup-okf-v0.2-<YYYYMMDD-HHMMSS>.tar.gz` (in-container
path — on the host this lives inside the `ai-memory-data` volume). The web home
shows a migration banner while that archive exists; **deleting the archive (after
verifying the migration) acknowledges it and clears the banner**.

After a major upgrade:

1. Pin/deploy `akitaonrails/ai-memory:2.0.0` (do not drift across majors on `:latest`).
2. Re-run `ai-memory install-hooks --agent <X> --apply` for **every** agent, then
   `ai-memory install-skills`. Run `ai-memory install-instructions` **only inside
   individual project repos** that want the snippet — **never** in `~` (creates a
   duplicate `~/AGENTS.md`) nor in `~/.config/ai-standards` (the global `AGENTS.md`
   keeps a short summary pointing to `core/10-memoria.md` instead of the managed block).
3. Verify `ai-memory status --json` (providers ok, spool draining) and that a
   SessionStart handoff still injects on Claude Code.

New CLI surface in 2.0 (all confirmed against `ai-memory --help`):

| Command | Purpose |
|---|---|
| `export-okf --project <P> --to <file>.tar.gz` | Export one project's wiki as an OKF v0.2 bundle |
| `user` / `api-key` | Multi-user attribution: human users, native `aim_` API credentials, deprecated 1.x compat tokens |
| `reorg` | Retro-fit sessions/observations to per-cwd projects (dry-run first; pages marked `is_latest=false` regenerate per project) |
| `move-session <UUID> --to <project>` | Move one session (or `--from-project` batch) with observations/handoffs/page in one transaction; dry-run without `--confirm` |
| `purge-project --confirm` | Delete a project entirely (pages, sessions, observations, handoffs, embeddings, workstreams) |
| `rename-project` / `move-project --confirm` | Rename within a workspace / true move (or merge) across workspaces |
| `audit-contamination` | Read-only SQL report of likely cross-project contamination |
| `setup-agent --to <dir>` | One-shot hook-bundle extraction + config snippet for docker hosts (no Rust toolchain) |
| `uninstall` | Remove ai-memory wiring from all detected agents (dry-run unless `--apply`) |
| `completions <bash\|zsh\|fish\|powershell\|elvish>` | Shell completions generated from the real command tree |
| `auth login/logout/status` | Optional upstream LLM provider credentials |
| `embed` | Backfill embeddings for latest pages (`--dry-run`, `--force`); watch `latest_pages_missing_embeddings` in `status` |

MCP-side 2.0 additions: `as_of` time-travel on reads/query, `explain: true` score
provenance, typed edges (`causes` / `fixes` / `contradicts`), handoffs single-use
per owner with opt-in `shared: true`, and an opt-in cross-session managed workstream
(`ai-memory run` / `show` / `continue` / `resume`) that adds the portable visible-event
ledger on top of hook capture.

MCP-side 2.4 additions: cross-project messaging (`memory_message_send` / `list` /
`pop` / `cancel` + the `ai-memory-messaging` Agent Skill), `pin_first`,
`include_superseded`, and opt-in `answer: true` + `reasoning` synthesis. Scope
resolution now distinguishes **session-aware** clients (hook session id forwarded
on MCP requests) from **static** clients (plain HTTP MCP — ZCode confirmed), which
fall back to the server's shared slot and should pass `workspace` + `project`
explicitly when precision matters.

MCP and CLI-side 2.6 additions:
- **Cross-project profile (`profile/`)**: shared user habits delivered as a fenced digest at session start. Commands: `ai-memory profile status | list | show | forget | review | rebuild | apply`. Scopes: `scope: "profile"` in `memory_write_page` / `memory_delete_page`. Opt out a repository via `[profile] contribute = false` / `consume = false` in `.ai-memory.toml`.
- **`ai-memory-wikisync`**: read-only tool companion to mirror allowlisted wiki pages into project repositories.
- **Prefix cache ordering**: consolidation prompts reordered for prefix-cache reuse in LLM providers.
- **Agent session consolidation**: `memory_write_page` with `session_id` stamps `observation_generation`, preserving agent-consolidated pages without server background overwrite.
- **Query intent routing**: Portuguese session recall phrases (`"última sessão"`, `"onde paramos ontem"`, `"decisão anterior"`).
- **Project coordinate aliases & identity**: `.ai-memory.toml` `aliases = ["former-name"]` and `identity_style = "path" | "host_path"`.
- **Copilot CLI support**: `install-hooks --agent copilot-cli` and `install-mcp --client copilot-cli`.
- **Claude Code project hooks**: `install-hooks --agent claude-code --scope project`.
- **`[handoff].create_on_session_end`**: server configuration to control automatic handoff creation.

## 3c. v3.0 upgrade (2026-10-15)

Upgraded in place: Docker server + native CLI on **homeserver** and the
native CLI on the **Mac** (server 3.0.0 = CLI 3.0.0). Rollback is only via
the pre-3.0 backup
`~/deploy/ai-memory/backups/ai-memory-pre-3.0-20261015-013057.tar.gz`
(migrations V77–V80 are forward-only; restore it with a 2.6.3 binary).

Behavior changes that matter here:
- `memory_query` and scoped `/api/v1/search` now use the **hybrid ranker**
  with the **observation stream on by default**. Opt-out:
  `[retrieval] observation_stream = false`.
- The 1.x token commands (`user add|expire|revive|rotate-token`) and their
  admin endpoints are removed (not used in this homelab; old tokens keep
  working as `legacy-user-token` API keys, managed with `api-key`).
- `doctor` gained capture-coverage per project, Codex hook-trust and spool
  checks; `status`/`doctor` print the auth posture.
- Web UI: `/web/health` (root-only), page history/diff, session replay.
- New harness support: muse, droid, copilot CLI; Claude Code / Codex
  marketplace plugins exist (not adopted here).
- Known issue: `doctor`/`backfill` on 3.0.0 is slow on very large projects
  (`GET /admin/sessions/by-agent` can 504 through the proxy); fixed upstream
  after 3.0.0 (#1257). Workaround: run it inside the container.

Wiring refreshed (idempotent) — homeserver:
claude-code, codex, cursor, gemini-cli, antigravity-cli, command-code, grok,
devin, kimi-code, opencode2, pi, zcode + **copilot-cli** (new; hooks bundle
extracted from the release `ai-memory-hooks.tar.gz`), global skills
(`install-skills --scope global --agent both` and `--agent grok`).
Mac: same list + **omp** + **muse** (hooks + `install-mcp --client muse`,
mcp-bridge stdio entry).

Pending on each host when its agents restart:
- Codex: run `/hooks` once and trust the refreshed hooks, else sessions are
  not captured.
- Restart agents to load refreshed plugins/extensions (OpenCode, Pi, OMP,
  Muse; ZCode hooks load at start).

Ops notes:
- Pause the `check-aimemory-llm` cron during any future upgrade window (it
  force-recreates the container) and re-enable it after
  `./switch-llm.sh status` confirms `llm-test` + `status --json` on the new
  binary. `check-docker` may send one transient Telegram alert on the recreate.

## 3d. v3.3.0 upgrade (2026-10-30)

In-place upgrade of the homeserver container and of the native clients on
the Mac and on homeserver. CachyOS (`203.0.113.26`) was powered off and was
not upgraded. Rollback of this generation is the 3.3.0 backup below plus the
`akitaonrails/ai-memory:3.0.0` image restored into a new volume. Do not point
the 3.0.0 image at a volume already migrated to 3.3. The pre-3.0 tarball
remains the rollback to 2.6 only.

| Piece | Value |
|---|---|
| Server image | `akitaonrails/ai-memory:3.3.0` (compose default; no `AI_MEMORY_IMAGE` in `.env`) |
| Healthcheck | `start_period: 120s`, `timeout: 20s`, `interval: 30s`, `retries: 3` |
| Memory limit | `512m` after the first boot (first boot used `2g`; RSS settled near 45MiB) |
| CPU limit | `0.5` (unchanged) |
| Command | `serve --transport http --bind 0.0.0.0:49374 --enable-web` (stateless HTTP; no `--http-stateful`) |
| Container probe | `docker exec ai-memory ai-memory llm-test --server` (not a client-side `llm-test`) |
| Mac client | `~/.local/bin/ai-memory` 3.3.0 |
| Homeserver client | `~/.local/bin/ai-memory` 3.3.0 |
| ai-jail | 2.13.1 on the Mac and on homeserver (`~/.local/bin/ai-jail`) |
| Backup | `~/deploy/ai-memory/backups/ai-memory-pre-3.3.0-20261030.tar.gz`, 1045223678 bytes, sha256 `61479ce9c5cd5d66b41ac11f4fb4a58455588f7c075e6e08de9134fa53350e7b`, `gzip -t` ok |

The `check-aimemory-llm` crontab line was commented for the window and
restored after `llm-test --server` and `status` were good. Schema migrations
V92–V95 applied on first boot. Page, session, and observation counts stayed
at or above the pre-upgrade snapshot. Embeddings reported 0 latest pages
missing. No new opt-in server features were enabled.

Generated plugins are a separate copy from the data-dir `hooks/` tree.
`ai-memory upgrade` refreshes the binary and the staged hook scripts;
`install-hooks` / `install-mcp` / `install-skills` still have to be re-run
for each agent. This was a 3.0 → 3.3 jump inside the same major.

OpenCode was installed with `--agent opencode` (and `--client opencode`).
3.3 probes the binary and, on the V2 CLI present here (`opencode` 2.2.0),
writes `~/.config/opencode/plugins/ai-memory-opencode2.ts`. `opencode2` was
not passed. Antigravity global skills were written to
`~/.gemini/config/skills` and `~/.gemini/antigravity-cli/skills`.
`install-hooks` was not given `--auth-token`. Generated plugins read the
mode-600 `<data-dir>/auth-token` file. HTTP MCP entries that would have
inlined a bearer, or that would have dropped an existing header, were left
as they were. Muse stayed a stdio `mcp-bridge` entry.

Codex on each machine still needs one interactive `/hooks` trust after the
hook JSON changes. `ai-memory doctor` on the Mac (project `ai-standards`)
completed and did not 504.

### CachyOS client follow-up (2026-11-02)

Desktop `cachy-x570` (`203.0.113.26`) was powered on and verified against
the Pi server at `https://aimemory.example.com`. No installer
was re-applied: existing wiring was verified working instead, and
`ai-memory doctor` reported every recently-used harness captured.

| Piece | Value |
|---|---|
| Client | `ai-memory` 3.3.1 (server 3.3.0, no skew) |
| ai-jail | 2.14.0 (>= 2.13.1 target) |
| ai-launcher | 1.1.3, `--doctor` clean; no `~/.local/share/ai-launcher/bin/ai-memory` layout on this host |
| Server wiring gap | non-interactive shells had no `AI_MEMORY_SERVER_URL` and fell back to loopback, spooling 31 events; `~/.zshenv` now sources `<data-dir>/hook.env` and exports the URL |
| Spool | `recover` delivered 29/31; 2 quarantined events await correlated-transcript backfill |
| Pending | Codex `/hooks` trust still owed by the user on this machine |

Agent wiring verified in place (ids, none refreshed): `zcode` (hooks + MCP in
`~/.zcode/cli/config.json`), `claude-code` (`~/.claude/settings.json`),
`codex` (hooks installed, untrusted), `opencode` (V2 2.2.5, MCP entry in
`~/.config/opencode/opencode.json`), `pi`, `copilot-cli`
(`~/.copilot/hooks/ai-memory.json`), `grok` (managed handoff rule), plus 6
managed skills each under `~/.zcode/skills` and `~/.agents/skills` with the
`ai-memory-managed` markers. `~/.zcode/AGENTS.md` carries no ai-memory
routing block (optional; session-start injection already works).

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
For finer fixes: `ai-memory move-session` (one session or a whole project's, real
dry-run without `--confirm`), `ai-memory reorg --dry-run` (retro-fit sessions to the
per-cwd project), `ai-memory audit-contamination` (read-only report).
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
