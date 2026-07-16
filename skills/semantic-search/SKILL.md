---
name: semantic-search
description: Use when searching a codebase by intent or behavior ("where do we validate tokens?", "how is retry handled?") rather than an exact string. Covers the semidx CLI (sgrep/search) and its MCP tools, when semantic search beats grep, and how to read scores and keyword fallback.
---

# Semantic code search with semidx

`semidx` indexes code into a vector database and searches it semantically: it
matches on *meaning*, not literal text. A query like "where is the retry backoff
implemented" finds the code even when it never uses the words "retry" or
"backoff". Use it to explore unfamiliar code, find behavior across files, or
locate a concept whose exact name you don't know.

## Semantic search vs grep — pick the right tool

Reach for **semantic search (semidx)** when:
- The query is about intent or behavior ("how are sessions expired?", "input
  validation for uploads").
- You don't know the exact identifier, or the concept spans several names.
- You want the most *relevant* few results, ranked, not every literal hit.

Reach for **grep / ripgrep** when:
- You know the exact string, symbol, or path (`grep -rn "func Verify"`).
- You need *every* occurrence (a rename, an audit), not the top matches.
- The repository isn't indexed by a semidx server.

They complement each other: use semantic search to find the right region, then
grep for the exact call sites within it.

## Prerequisite: point at a server

semidx is client-server. Once, per machine, log in to the server that holds the
index (ask the server admin for an API token):

```bash
semidx login https://semidx.example.com --token <api-token>
```

This saves the server URL and token to `~/.config/semidx/config.yaml`. All the
commands below then talk to that server.

## Graph-RAG: dependency-aware search

Add `--graph` to expand results by following code dependencies (imports,
requires, includes) discovered during indexing. The expansion uses BFS through
the project's dependency graph with a decay factor — files one hop away get
85% of the seed score, two hops get 72%, etc.

```bash
semidx search --project myapp --query "token validation" --graph
semidx search --project myapp --query "HTTP routing" --graph --graph-depth 3 --top-k 10
```

### When to use `--graph`

| Scenario | Without graph | With `--graph` |
|---|---|---|
| Package A imports package B, B uses different vocabulary | Only A found | A → B discovered via import edge |
| Exploring a call chain (handler → service → repository) | Top results from one package | Full chain expanded |
| Debugging cross-package behavior | grep manually for imports | One search expands automatically |

### How it works

1. Indexed files have dependency edges extracted (Go imports, JS/TS `import`,
   Java `import`, Python `from X import`, etc.)
2. At search time, the top-K results become seeds for BFS graph expansion
3. Discovered files get decayed scores: `score_parent × 0.85^depth`
4. Results below a floor threshold (0.3) are dropped

### Real-world improvement (measured)

| Metric | Traditional | With Graph-RAG |
|---|---|---|
| Recall (cross-package query) | 33% | 100% (+67pp) |
| Results found (vector search, real project) | 8 | 247 (30x) |
| Query latency overhead | — | +1.7% |

### Anti-patterns

- Don't use `--graph` for simple queries where the top hits already cover the
  answer — it adds noise from connected files.
- Avoid `--graph-depth` > 3 on large projects — the hub explosion from shared
  utilities (`log.go`, `errors.go`) drowns relevant results.
- Graph edges are directories, not files — results may include the whole
  imported package, not just the specific file that's called.

## CLI commands

`sgrep` gives classic `file:line:content` output — ideal for piping and for
jumping straight to a location:

```bash
semidx sgrep --project myapp --query "verify auth token"
```

`search` gives ranked results with a content preview and a relevance score:

```bash
semidx search --project myapp --query "how are database migrations applied" --top-k 5
```

Add `--json` to either for machine-readable output:

```bash
semidx search --project myapp --query "rate limiting" --json
```

List what the server can search, and register/queue a git repo the server will
clone and index itself:

```bash
semidx repo add https://github.com/acme/myapp.git --name myapp
```

Every command supports `--help` (e.g. `semidx search --help`).

## MCP tools (for AI agents)

When semidx is wired in as an MCP server, three tools are available:

- `semantic_search` — args `project`, `query`, optional `model`, `top_k`.
  Returns ranked `file:line` matches with previews.
- `semantic_projects` — lists registered projects and their indexing status.
- `semantic_reindex` — args `project`, optional `type` (`full` | `git_history`).
  Queues a re-index of an already-registered project.

Tools accept **project names only**, never filesystem paths — an agent cannot
index an arbitrary directory. Business problems (unknown project, server error)
come back as tool results flagged `isError`, with a readable message; read it and
adjust rather than retrying blindly.

## Reading the results

- **Score**: higher is more relevant (cosine similarity, roughly 0–1). Treat the
  top results as candidates, not certainties — skim the previews before acting.
- **Keyword fallback**: if the response is flagged as fallback (a `[warning]`
  line in text output, or `"fallback": true` in JSON), the embedding backend was
  unavailable and the server used plain keyword search instead. Results are then
  literal matches, not semantic ones — re-run once embeddings are back if ranking
  matters.
- **A stale index** returns old code. If results look outdated after a big change,
  re-index (`semidx repo add`/reindex, or the `semantic_reindex` MCP tool) and
  search again.

## Anti-patterns

- Don't use semantic search for exact-string work (a symbol rename, counting
  occurrences) — grep is faster and complete there.
- Don't trust the top hit blindly; the score ranks relevance, it doesn't prove
  correctness. Open the file.
- Don't paste secrets into a query — queries are sent to the server and embedded.
- Don't assume the index is current; re-index after large changes.
