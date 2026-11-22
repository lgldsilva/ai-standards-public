# 30 — Git Workflow

**Mandatory** rules. The hooks in [../git-hooks/](~/.config/ai-standards/git-hooks) enforce whatever is verifiable.

## 1. Worktrees always originate from updated `main`
Never create a worktree/branch from a stale local state or from an arbitrary branch.

```bash
ai-standards new-worktree minha-feature      # faz fetch + cria a worktree de origin/main
```

The script (`bin/new-worktree.sh`):
1. `git fetch origin`
2. creates the worktree at `../<repo>-<nome>` from **`origin/main`**
3. creates the branch `feature/<nome>` (or the appropriate prefix)

**Why:** worktrees starting from stale bases accumulate divergence and generate late, costly conflicts.

## 2. Pull-before-commit (and before push)
Before any commit, check if the base has advanced on the remote and **integrate before proceeding**.

```bash
git fetch origin
git rebase origin/main        # ou a branch base; resolva conflitos cedo
```

The `pre-commit` **blocks** if the remote base branch is ahead of your local base
(there are new commits to pull). The message guides the `fetch`/`rebase`.

**Why:** integrating early and in small steps avoids the "big bang merge".

## 3. Never commit directly to `main`
Always work on a branch. `main` only receives via merge/PR with green gates (tests, Sonar, depcheck).
`init.defaultBranch = main` on all machines.

### 3a. Worktree by default; branch always — even in the repo's own folder

Every **new** request starts in a **new worktree** from an updated base (§1).
Two standing exceptions:

- **Continuing work**: a request that continues an existing unmerged branch
  (review fixes on an open PR, incremental pieces of the same pedido) stays on
  that branch — the branch is already the isolated workspace. Fetch and rebase
  on the updated base first (§2).
- **Own-folder exception**: working directly in the repo's existing folder
  requires the user to ask for it explicitly in the session. Even in that
  exception, a **dedicated work branch** is mandatory: never work loose on the
  checkout's current branch, and never on `main`.

```bash
# exception path (user explicitly asked to work in the repo folder itself):
git fetch origin                                    # §1: updated base, always
git checkout -b feature/<slug> origin/main   # never work loose on main
```

**Why:** loose work in the repo folder mixes requests in one checkout and
invites direct-to-`main` commits; the worktree-by-default rule keeps each
request isolated, the branch-always rule keeps even the exception gated
(§3, PR with green gates), and the continuation exception avoids pointless
branch forks when one pedido spans several rounds of fixes.

## 4. Conventional Commits (mandatory)
Format validated by the `commit-msg` hook:

```
<tipo>(<escopo opcional>): <descrição no imperativo>

[corpo opcional]
[rodapé opcional: BREAKING CHANGE / refs]
```

Accepted types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.

Examples:
```
feat(auth): add rotating refresh token
fix(api): handle upstream timeout on /orders
test(domain): cover negative balance edge case
```

## 5. Branch naming
`feature/<slug>`, `fix/<slug>`, `chore/<slug>`, `hotfix/<slug>`. Slug in kebab-case, descriptive.

## 6. Hook chaining
Since `core.hooksPath` is global, it overrides the repository's `.git/hooks`. Therefore the hooks
in this repository **chain** project-local hooks, if they exist
(`.git/hooks/<nome>.local`, `.husky/<nome>`, or the project's `scripts/hooks/<nome>`). See [_lib.sh](~/.config/ai-standards/git-hooks/_lib.sh).

> ⚠️ **Never run `lefthook install` / `husky install` / `pre-commit install` on a machine
> using these standards.** Those installers write into whatever directory `core.hooksPath`
> points at — which is `~/.config/ai-standards/git-hooks/`. They **overwrite** the
> ai-standards hooks with their own shim (keeping a `.old` backup), silently disabling
> "no direct commit to `main`" and pull-before-commit **in every repository at once**, with
> no error message. This happened on `homeserver` on 2026-07-24.
>
> Use the chaining mechanism above instead: put the project's checks in
> `.git/hooks/<name>.local` or `.husky/<name>` and let the ai-standards hook call them.
> `bin/doctor.sh` compares `git-hooks/` against `HEAD` and reports the clobber; if it
> already happened, restore with
> `git -C ~/.config/ai-standards restore --source=HEAD -- git-hooks/`.

## 7. Hook bypass (`AI_STANDARDS_SKIP`) — only with human authorization

`AI_STANDARDS_SKIP=1` **alone does not skip anything**. The skip only occurs if **all** of the following are true:

1. **Human opt-in** in `~/.config/ai-standards/standards.env` (gitignored):
   ```bash
   AI_STANDARDS_ALLOW_SKIP=1
   ```
2. In the command: `AI_STANDARDS_SKIP=1`
3. Auditable reason: `AI_STANDARDS_SKIP_REASON='…'` with **≥ 15 characters**

```bash
# Example (only after opt-in in standards.env):
AI_STANDARDS_SKIP=1 \
AI_STANDARDS_SKIP_REASON="emergência: runner sem rede; CI validará o PR #42" \
git push
```

**AI agents:** forbidden to set `AI_STANDARDS_ALLOW_SKIP`, `AI_STANDARDS_SKIP` or
`AI_STANDARDS_SKIP_REASON` without **explicit user order in the current session prompt**.
If a gate fails: fix the root cause, or stop and ask — never silent bypass.
The agent-facing rules (never export, never edit the env file, fix-or-ask) are
normative in [80-ia-coding.md §2b](~/.config/ai-standards/core/80-ia-coding.md);
this section owns the mechanics (the three conditions and the guard scope).
If the two ever disagree, §2b of `core/80` wins for agent behavior, and this
section wins for hook mechanics.

[agent-hooks/guard-hook-bypass.py](~/.config/ai-standards/agent-hooks/guard-hook-bypass.py),
wired by `sync-agents.sh`, catches `AI_STANDARDS_SKIP*=`, `--no-verify`, `git commit -n`,
`core.hooksPath` overrides and enabling `AI_STANDARDS_ALLOW_SKIP` in `standards.env`. Claude Code
turns them into a permission prompt, even in auto mode; Codex, Gemini CLI, Cursor, OpenCode, pi,
ZCode and Antigravity reach the same guard through their own bridges (see README, "Bypass guard" row) —
the regex match is **best-effort** (a crafted shell string can evade it); the git hooks and the
Gitea branch protection on `main` remain the real barrier on every harness.
See [80-ia-coding.md](~/.config/ai-standards/core/80-ia-coding.md).
