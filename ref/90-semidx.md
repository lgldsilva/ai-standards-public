# 90 — Semantic Code Search (semidx)

> **Status: PAUSED since 2026-09-25.** Agents did not adopt it: 2 searches in the
> 15 days before the pause, 0 `semantic_search` calls vs 242 greps in 30 days of
> Claude transcripts, even with the MCP enabled. Server-side embeddings on the
> homelab Ollama took ~6 s cold, and pushed indexes went stale without a manual
> `semidx push`. Better hardware or a paid embedding provider would fix latency,
> but the cost outweighs the benefit today.
>
> What was turned off: the `semidx` MCP entry in every harness config (Claude,
> Codex, OpenCode, Cursor, Crush, Pi, Kimi, MiMo) and the six semidx skills,
> moved to `~/.local/share/semidx-skills-parked/`. To re-enable: flip the MCP
> entries back on, run `semidx skills install`, and restore principle 7 in
> `AGENTS.md`. The rest of this document is kept for that case.

The user uses the **semidx** tool for semantic (vector) and keyword (FTS5) search across code and documents. This guide instructs AI agents on how to index projects, perform advanced (composite) searches, and use the tool's features to optimize engineering tasks.

---

## 1. How to Index Projects (Indexing)

Indexing scans code files, extracts smart chunks based on scope/line boundaries, and stores their data and embedding vectors in the database.

### A. Local Indexing (Standalone SQLite)
Useful for quick local exploration on laptops or offline environments. Data is written locally to `index.db` without needing the central server.

```bash
# Basic local indexing of the current directory
semidx index --local --project .

# Local indexing including recent git commit history (messages and diffs)
semidx index --local --project . --git

# Quick local indexing based on keyword only (no embeddings, ideal if no API keys are configured)
semidx index --local --keyword --project .
```

### B. Remote Indexing (Central Server)
To send data from the local machine to the central remote server (Raspberry Pi/hosted) for shared storage and search:

```bash
# Sends local files to the remote server for indexing (the server handles chunking and embeddings)
semidx push --project .

# Sends pre-computed local files (the client handles chunking and local embeddings, saving server CPU)
semidx push --project . --embed-locally
```

### C. Remote Git Repository Registration (Server-Side)
For the remote server to manage, clone, and keep the Git repository automatically indexed from the Gitea/GitHub origin:

```bash
# Registers and clones the repository directly on the remote server
semidx repo add https://git.example.com/owner/repo-name.git
```

---

## 2. How to Search (Semantic and Composite Queries)

> [!IMPORTANT]
> **Mode Differences (Local vs. Remote):**
> - **Remote Mode (Default when logged in):** The `--project <project_name>` flag is **required**. The remote server requires the project to be specified in the API path.
> - **Local Mode (`--local`):** The `--project` flag is optional; when empty, semidx infers the local project from the current directory.

### A. Semantic Search (Natural Language)
The embedding model resolves contextual intent and synonyms, locating files even if they don't contain the exact query words.

```bash
# Semantic search by intent on the remote project
semidx search --project golang --query "how to handle timeouts in HTTP connections"

# Semantic search by intent forcing local cache (local SQLite)
semidx search --local --project semidx --query "structured HTTP error handling"
```

### B. Keyword Search / FTS5 Syntax (Pure Text)
If the server has no active AI provider or you want to search for exact literal terms (function names, constants, flags), use keyword mode. It processes multiple space-separated terms with intelligent `OR` logic.

```bash
# Search for literal compound terms on the remote repository
semidx search --keyword --project semidx --query "HTTPError isHTTPNotFound errors.As"

# Search for compound terms on the local database
semidx search --local --keyword --project semidx --query "XDG_CONFIG_HOME os.UserConfigDir"
```

### C. Semantic Grep (`sgrep`)
Returns results formatted in classic UNIX grep format (`file:line:content`), ideal for chaining with other shell commands (pipes) or direct reading by AI scripts:

```bash
# Runs a search and formats one line per match
semidx sgrep --project golang --query "goroutine workers pool"
```

---

## 3. Other Useful Search and Indexing Flags

* `--top-k <N>`: Limits the number of returned chunks (default: 5). If you need more technical context, increase to 10 or 15.
* `--json`: Returns structured results as JSON, ideal for reading by automation scripts or robust AI processing.
* `--verbose`: Shows detailed progress logs of indexed files or errors found during scanning.
* `--max-files <N>`: Limits the number of indexed files (great for quick tests on massive repositories).

---

## 4. Graph-RAG: Dependency Graph-Expanded Search

The `--graph` flag activates dependency graph expansion. Instead of returning only
the top-K semantic matches, semidx follows import/dependency edges
extracted during indexing (Go imports, JS/TS `import`, Java `import`, Python
`from X import`, etc.) and discovers connected files that use different
vocabulary.

```bash
# Expansion with default depth (2 hops)
semidx search --project myapp --query "token validation" --graph

# Expansion with custom depth
semidx search --project myapp --query "HTTP routing" --graph --graph-depth 3
```

### When to use `--graph`

| Scenario | Without graph | With `--graph` |
|---|---|---|
| Package A imports B, B uses different vocabulary | Only A found | A → B discovered via edge |
| Exploring a call chain (handler → service → repo) | Top results from one package | Full chain expanded |
| Cross-package debugging | Manual grep on imports | One search expands automatically |

### How it works

1. During indexing, dependency edges are extracted from imports
2. On search, the top-K results become seeds for BFS on the graph
3. Discovered files receive a decayed score: `parent_score × 0.85^depth`
4. Results below the floor (0.3) are discarded

### Performance (measured on real projects)

| Scenario | Traditional | With Graph-RAG |
|---|---|---|
| Recall (cross-package query) | 33% | 100% (+67pp) |
| Results (vector search, real project) | 8 | 247 (30×) |
| Latency overhead | — | +1.7% |

### Anti-patterns

- Do not use `--graph` for simple queries where the top hits already cover the answer — it adds noise.
- Avoid `--graph-depth` > 3 on large projects — hub explosion (`log.go`, `errors.go`) drowns relevant results.
- Edges target directories, not individual files — the entire package shows up, not just the called file.

---

## 5. Code Intelligence (structural queries via dependency graph)

Beyond semantic search (meaning) and grep (literal text), semidx answers
**relationship** questions — who depends on this, what breaks if I change it,
what's unused, what symbols changed between refs. These tools read the indexed
dependency graph (`file_dependencies`) + tree-sitter symbols, surfacing
cross-file structure no text search can.

> [!IMPORTANT]
> **Standalone / local mode only.** The code-intelligence tools run against a
> **local index** (`semidx index --local --project .`). Against the remote
> server they return an in-band "standalone/local mode only" message (remote
> HTTP endpoints are pending). To use them in an agent, point the MCP server at
> a local index.

### The five tools (MCP) / commands (CLI)

| Tool (MCP) | CLI | Answers |
|---|---|---|
| `semantic_callers` | `semidx callers <file:line>` | who imports/depends on this symbol's package |
| `semantic_explain` | `semidx explain <file:line>` | symbol kind/location, deps, importers, related tests |
| `semantic_impact` | *(MCP-only)* | **blast radius** — transitive reverse deps up to `depth` (default 5, max 10) |
| `semantic_deadcode` | `semidx dead-code` | unused symbols (`confirmed` safe / `public-api` review) |
| `semantic_diff` | `semidx diff <ref1>..<ref2>` | new/removed/changed-signature symbols between git refs |

Args (MCP): `project?`, `file`, `line`, plus `depth?` for impact and `ref_range` for diff. `project` defaults to the project enclosing the current directory.

### The impact-before-refactor reflex (do this every time)

Before changing, renaming, deleting, or altering the signature of **any**
function/type/method — especially one you didn't write — run `semantic_impact`
on it first. One tool call prevents most refactor regressions:

1. `semantic_impact file=<path> line=<n> depth=5` → see the blast radius.
2. If many depth-1 files → narrow the change, or plan to update/test each.
3. After editing: `semantic_diff ref_range=main..HEAD` → confirm you touched
   exactly the intended symbols.

| Depth-1 callers | Risk |
|---|---|
| 0 | safe to change |
| 1–3 | update each caller in the same change |
| many | high risk — prefer additive change or a deprecation path |

For exported symbols, even 0 internal callers may have **external** consumers —
never delete blindly; deprecate instead.

### vs grep and semantic search

- **grep** finds literal call sites only in files you name; use it to pinpoint
  the call expression *after* `callers`/`impact` point you at the files.
- **semantic_search** locates a symbol by behavior when you don't know the name;
  then switch to `callers`/`impact` for the relationships around it.

### Stale search previews

`semantic_search` hits now carry a best-effort `stale` flag (on-disk content
hash ≠ indexed hash). A `[stale]` hit means the preview may be outdated —
**re-read the file** before editing. Re-index after large changes.

---

## 6. AI Usage Guidelines and Routing (Auto-Index)

> **Paused — applies only after re-enabling semidx.** While paused, use `grep`/`rg` and read files directly.

When starting a development session or entering a project, the AI should follow this decision flow:

1. **Check Status:** Run `semidx status --project .` (or the MCP tool `semantic_status`).
2. **If the project is "ready" (files > 0):**
   - Use semantic search (`semidx search` / `sgrep` or the MCP tool `semantic_search`) for queries by intent, concept, or behavior (e.g., "how are sessions expired").
   - Use `grep`/`rg` to search for exact strings, specific identifiers, or constants (e.g., "MAX_RETRIES").
3. **If the project is not found ("not found" or files = 0):**
   - For small projects (≤ 500 files): Ask the user if they want to index now (takes ~30s). If yes, run `semidx index --project .`.
   - For large projects (> 500 files): Start indexing in the background (`semidx index --project . &`) and use `grep`/`rg` in the meantime.
4. **Relationship / refactor questions:** Before changing, renaming, deleting, or altering the signature of any function/type/method, run the code-intelligence tools (§5): `semantic_impact` first to see the blast radius, `semantic_callers`/`semantic_explain` to confirm deps and tests, and `semantic_diff main..HEAD` after editing to verify the intended symbols changed. Prefer these over blind edits and over grep when the caller set is not obvious.
5. **Staleness Check:** Before refactorings or critical searches, verify that the indexed file count matches reality and re-index (`semidx index` or `semidx push`) if outdated. Treat any `semantic_search` hit flagged `[stale]` as a signal to re-read the file from disk before editing.

---

## 7. Configuration, MCP and semidx Administration

The `semidx` tool has infrastructure features that can be orchestrated:

### A. Configuration (`semidx config`)
Persists API keys for embedding providers and the chosen backend in `~/.config/semidx/semidx.env`.
- List active settings: `semidx config list`

### B. MCP Integration (`semidx mcp`)
The `semidx` tool can act as a Model Context Protocol server.
- Start the MCP server (communication via stdio): `semidx serve` (starts the web API and exposes MCP) or run `semidx mcp serve`.
- Automatic MCP installation in AI editors/clients (Claude Code, Cursor, Windsurf, VS Code, pi, OpenCode, Crush, Copilot, Gemini CLI, etc.):
  ```bash
  semidx mcp install
  ```
- **Tool surface:** `semantic_search`, `semantic_status`, `semantic_projects`,
  `semantic_reindex`, `semantic_ask` (RAG), plus the five code-intelligence tools
  `semantic_callers`, `semantic_explain`, `semantic_impact`, `semantic_deadcode`,
  `semantic_diff` (see §5 — standalone/local only). Search results carry a
  best-effort `stale`/`indexed_at` freshness signal.

### C. Skill Installation (`semidx skills`)
semidx comes with built-in skills that teach agents how to use it.
- Install skills in the agent/editor of choice:
  ```bash
  semidx skills install --target claude-code
  semidx skills install --target cursor
  ```
  *(Note: A global semidx skill for Antigravity 2.0 lives at `~/.gemini/config/skills/semidx/SKILL.md`)*.

### D. Multi-Branch Indexing
For repositories with active development across multiple simultaneous branches, index each branch separately:
```bash
semidx index --project . --branch main      # Creates the project "repo-name@main"
semidx index --project . --branch develop   # Creates the project "repo-name@develop"
```

