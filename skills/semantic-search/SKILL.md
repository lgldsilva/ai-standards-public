---
name: semantic-search
description: Use when searching a codebase by intent or behavior ("where do we validate tokens?", "how is retry handled?") rather than an exact string. Covers the semidx CLI (sgrep/search) and its MCP tools, when semantic search beats grep, and how to read scores and keyword fallback.
---

# Semantic code search with semidx

`semidx` indexes code into a vector database and searches by *meaning*, not
literal text. Full CLI, Graph-RAG, MCP, and ops reference:

→ **[ref/90-semidx.md](~/.config/ai-standards/ref/90-semidx.md)**

## When to use this skill (vs grep)

| Use **semidx** | Use **grep / ripgrep** |
|---|---|
| Intent/behavior ("how are sessions expired?") | Exact string/symbol/path |
| Unknown identifier; concept spans names | Need *every* occurrence (rename/audit) |
| Ranked top-N relevance | Repo not indexed |

Complement: semantic search finds the region; grep finds exact call sites inside it.

## Prerequisite

```bash
semidx login https://semidx.example.com --token <api-token>
# → ~/.config/semidx/config.yaml
```

## Quick commands

```bash
semidx sgrep --project myapp --query "verify auth token"
semidx search --project myapp --query "how are database migrations applied" --top-k 5
semidx search --project myapp --query "token validation" --graph   # Graph-RAG; see ref
semidx repo add https://github.com/acme/myapp.git --name myapp
```

## MCP (agents)

- `semantic_search` — `project`, `query`, optional `top_k` / `graph`
- `semantic_projects` — list registered projects
- `semantic_reindex` — queue re-index (registered projects only)

Project **names** only, never arbitrary filesystem paths. On `isError` results,
read the message; do not blind-retry.

## Reading results

- Higher score ≈ more relevant — skim previews; do not trust top hit blindly.
- Keyword fallback flag → embeddings down; results are literal, not semantic.
- Stale index after big changes → re-index (see ref).

## Anti-patterns

- Exact-string work → grep.
- Secrets in queries (sent to server and embedded).
- Assume index is current after large refactors.
