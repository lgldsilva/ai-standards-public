# 90 — Semantic Code Search (semidx)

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
semidx repo add https://gitea.homeserver.lan/owner/repo-name.git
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

## 5. AI Usage Guidelines and Routing (Auto-Index)

When starting a development session or entering a project, the AI should follow this decision flow:

1. **Check Status:** Run `semidx status --project .` (or the MCP tool `semantic_status`).
2. **If the project is "ready" (files > 0):**
   - Use semantic search (`semidx search` / `sgrep` or the MCP tool `semantic_search`) for queries by intent, concept, or behavior (e.g., "how are sessions expired").
   - Use `grep`/`rg` to search for exact strings, specific identifiers, or constants (e.g., "MAX_RETRIES").
3. **If the project is not found ("not found" or files = 0):**
   - For small projects (≤ 500 files): Ask the user if they want to index now (takes ~30s). If yes, run `semidx index --project .`.
   - For large projects (> 500 files): Start indexing in the background (`semidx index --project . &`) and use `grep`/`rg` in the meantime.
4. **Staleness Check:** Before refactorings or critical searches, verify that the indexed file count matches reality and re-index (`semidx index` or `semidx push`) if outdated.

---

## 6. Configuration, MCP and semidx Administration

The `semidx` tool has infrastructure features that can be orchestrated:

### A. Configuration (`semidx config`)
Persists API keys for embedding providers and the chosen backend in `~/.config/semidx/semidx.env`.
- List active settings: `semidx config list`

### B. MCP Integration (`semidx mcp`)
The `semidx` tool can act as a Model Context Protocol server.
- Start the MCP server (communication via stdio): `semidx serve` (starts the web API and exposes MCP) or run `semidx mcp serve`.
- Automatic MCP installation in AI editors/clients (Claude Code, Cursor, Windsurf, VS Code, etc.):
  ```bash
  semidx mcp install
  ```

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

