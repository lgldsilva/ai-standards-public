# Deepwork ops checklist (on-demand)

Operational checks for heavy orchestration sessions. **Normative orchestration
rules** live in [core/90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md).
Stack-specific commands live in [stacks/](~/.config/ai-standards/stacks).

Consult this page during deepwork close-out — not every casual coding session.

## Squash-merge when binaries or cleanup

Branches with large binary or cleanup commits (e.g. `git rm --cached`) use
**squash-merge** — a normal merge carries blobs to `main` permanently.

## Real probe, not just registration

Every new tool/surface is exercised via a **real call** (CLI, JSON-RPC, HTTP),
not only listed in `tools/list`. Registration-only harnesses are insufficient.

## `// deferred` / `// TODO` require tracking

Code markers (`// deferred`, `// TODO`, `// hook for future`, `// placeholder`)
without a progress-file entry are **invisible debt**. Each needs a `📐` line in
the deepwork progress file.

## Coverage on new packages before merge

New package/module must hit the coverage floor from
[50-testes.md](~/.config/ai-standards/core/50-testes.md) **before merge**, not
later on `main`. Sonar on main is too late. Per-stack commands: see stacks/.

## Explicit timeout on every network/DB operation

Every network or database syscall has a **timeout via context**. CLI commands
that touch a backend without a deadline freeze UX. Pattern vocabulary:
[70-patterns.md](~/.config/ai-standards/core/70-patterns.md) (timeout / circuit breaker).

## Accidental binary check before commit

```bash
git ls-files | xargs -I{} sh -c 'test -f "{}" && sz=$(wc -c < "{}") && [ "$sz" -gt 1048576 ] && file --mime "{}" | grep -qv "text/" && echo "BINARY: {} ($sz bytes)"' 2>/dev/null
```

Binaries >1MB that are not declared assets are suspicious of accidental commit.

## PR body mirrors progress file

If progress says `📐 sketch`, PR body must not say `✅`. Overestimating scope
breaks review trust. Status definitions:
[80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md) §5.

## Dead code: "is this called in production?"

Before closing a phase, verify new functions/types have production callers (not
only tests). Dead production symbols are a half-done feature symptom. Stack
greps: see stacks/.

## Don't ship inert stubs

If a function is **called** but does **nothing** (empty switch, comment-only
body), either implement minimal behavior or remove the call and mark `📐 sketch`.
Inert stub > missing function for false confidence.

## Verify CI picked up the push

After `git push`, confirm CI within ~5 min (API/UI + `git ls-remote`). Push
without CI confirmation = blind merge.

## Audit debt before merge

Scan the tree for debt markers (`TODO`, `FIXME`, `deferred`, `HACK`,
`placeholder`, `no-op`) outside tests and vendor/node_modules. Stack-specific
greps live under [stacks/](~/.config/ai-standards/stacks) (e.g. Go).

Each hit needs a progress-file `📐` entry and a plan.

## Parallelism limit per package

Do not launch more than **2–3** fixers in parallel on the same package or with
overlapping files — merge conflicts and FS races. Real parallelism is across
**disjoint** packages.
