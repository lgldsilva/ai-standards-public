---
name: gitea-pr
description: Create, review, approve, and merge PRs on a self-hosted Gitea (CI = Gitea Actions only). Reference playbook (delegate execution to the git-ops agent). Use when working the PR workflow — open/merge PRs, validate pre-push gates, or poll CI — on a project hosted on your Gitea instance.
---

# Gitea PR playbook

Host-specific values (forge host, WireGuard IP, credentials-file paths) come from the
installation's overlay/env — set `GITEA_HOST` (and `HOMELAB_CREDENTIALS` when using a
credentials file) before using the snippets. This file ships the mechanics only.

Projects live on **self-hosted Gitea** (`${GITEA_HOST:?set GITEA_HOST}`). No `gh`. Everything via **REST API** (+ git). **Never commit/push to `main`** — always a feature branch + PR.

**CI = Gitea Actions** (`.gitea/workflows/`). If the deployment ever ran Jenkins, it is decommissioned — do not trigger any Jenkins host, do not scaffold new Jenkinsfiles, do not wait on Jenkins webhooks. Older docs that mention Jenkins are historical only.

## End-to-end checklist (do this order)

1. **Worktree from updated `main`** (`ai-standards new-worktree` or `git worktree add -b feature/… origin/main`).
2. Implement + **unit-test pure logic** (no coverage hacks).
3. Ensure **`.ai-standards.env`** exists for Go repos with I/O packages (see below).
4. Run **project** validate (`./scripts/validate.sh` or stack equivalent) until green.
5. Commit (Conventional Commits). Global pre-commit must pass.
6. **Push** feature branch (token-auth if macOS keychain fails).
7. **Open PR** with Python JSON (not shell-embedded multiline JSON).
8. **Poll Gitea Actions** until all status contexts success (or fix failures).
9. **Merge only if user authorized** that merge (may trigger deploy via Actions/Watchtower).
10. Wait for **ref propagation** on `main`; then deploy/install only if the user asked (release binary, `updash --upgrade`, script env, etc.).

---

## 1. Token & API

```bash
CRED=""
for c in "${HOMELAB_CREDENTIALS:-}" "$HOME/.config/homelab/credentials.md" "$HOME/homelab/credentials.md"; do
  [ -n "$c" ] && [ -f "$c" ] && CRED="$c" && break
done
GT=""
[ -n "$CRED" ] && GT=$(grep -m1 'Gitea API token:' "$CRED" | sed 's/.*token: *//' | tr -d ' `')
# Fallback: the git credential store holds the same token on hosts that push over HTTPS.
[ -n "$GT" ] || GT=$(printf 'protocol=https\nhost=%s\n\n' "$GITEA_HOST" \
  | GIT_TERMINAL_PROMPT=0 git credential fill 2>/dev/null | sed -n 's/^password=//p')
[ -n "$GT" ] || echo "ERROR: Gitea token not found (credentials.md or git credential store)" >&2
API="https://$GITEA_HOST/api/v1/repos/<owner>/<REPO>"
# TLS verificado por padrão: *.internal serve Let's Encrypt (conferido
measured ssl_verify_result=0 on the deployment's hosts). Do not use -k/-s+k
# nem desabilite verificação — foi assim que um alerta de certificado virou
# ruído aceitável. `-k` só como último recurso documentado, e nunca em código
# de produção.
# Auth header: Authorization: token $GT
```

| Context | API base |
|---|---|
| DNS reachable | `https://$GITEA_HOST/api/v1/repos/<owner>/<REPO>` |
| LAN only (no DNS) | `http://<forge-wireguard-ip>:3000/api/v1/repos/<owner>/<REPO>` (from the overlay) |

### macOS git auth gotcha

`fatal: failed to store: -25308` is keychain noise. Preferred fix: use a
**one-shot inline credential helper**, never a token in the remote URL (an
interruption between set-url and scrub leaves the token in `.git/config` and
in shell history). `GT` is the token resolved in section 1:

```bash
# Token reaches git through a credential helper on THIS push only; the remote
# URL stays clean. No env var bypasses hooks — this is auth, not a gate skip.
# The helper supplies BOTH username and password, so git never prompts.
# export GT so the helper's child shell can see the value from section 1.
export GT
git \
  -c credential.helper= \
  -c credential.helper='!f() { echo "username=${GITEA_USER:-owner}"; echo "password=$GT"; }; f' \
  push -u origin <branch>
```

If a push absolutely requires embedding the token in the remote URL (some
sandboxed CI runners), do it in a single `set -e` command that scrubs in the
same shell, and verify with `git remote -v` afterwards. Never leave the token
in `git remote -v` long-term.

---

## 2. Pre-push coverage (Go)

If pre-push fails coverage and `COVER_PKGS` is missing, add `.ai-standards.env` matching CI instead of inventing exclude filters. Details and forbidden workarounds: `stacks/go.md`.

---

## 3. Local validation before push

Prefer the **project** script when present:

```bash
./scripts/validate.sh          # updash, etc.
# or
~/.config/ai-standards/scripts/validate.sh
```

Fix lint (`golangci-lint`), fmt, gosec, then push.

---

## 4. Branch, commit, push

```bash
# From updated main (worktree preferred)
git fetch origin
git worktree add -b feature/<slug> ../<repo>-<slug> origin/main

# Conventional Commits — enforced by commit-msg hook
git commit -m "$(cat <<'EOF'
feat(scope): imperative summary

Why this change exists.
EOF
)"

git push -u origin feature/<slug>
```

Direct push to `main`/`master` is **blocked** by pre-push.

---

## 5. Create PR — use Python (reliable JSON)

Shell `-d '{"body":"…\n…"}'` breaks on newlines/control chars. Prefer:

```python
#!/usr/bin/env python3
import json, os, subprocess, urllib.request, urllib.error

def token():
    # Same portable lookup as section 1 (HOMELAB_CREDENTIALS or the default
    # paths), then the git credential store. Never prompts; fails loudly when empty.
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0"}
    tok = subprocess.run(
        ["sh", "-c",
         'for c in "${HOMELAB_CREDENTIALS:-}" '
         '"$HOME/.config/homelab/credentials.md" "$HOME/homelab/credentials.md"; do '
         '[ -n "$c" ] && [ -f "$c" ] && { grep -m1 "Gitea API token:" "$c" '
         '| sed "s/.*token: *//" | tr -d " \\`"; break; }; done'],
        capture_output=True, text=True, env=env,
    ).stdout.strip()
    if not tok:
        out = subprocess.run(
            ["git", "credential", "fill"],
            input=f"protocol=https\nhost={os.environ.get("GITEA_HOST", "")}\n\n",
            capture_output=True, text=True, env=env,
        ).stdout
        tok = next((l.split("=", 1)[1] for l in out.splitlines() if l.startswith("password=")), "")
    if not tok:
        raise SystemExit("Gitea token not found (credentials.md or git credential store)")
    return tok

def api(repo, method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        f"https://{os.environ.get("GITEA_HOST", "")}/api/v1/repos/{os.environ.get("GITEA_OWNER", "owner")}/{repo}{path}",
        data=data,
        headers={"Authorization": f"token {token()}", "Content-Type": "application/json"},
        method=method,
    )
    # sem ctx customizado: verificação ON (LE cobre *.internal). Se um dia a CA
    # voltar a ser própria, instale-a no trust store do SO em vez de aceitar
    # qualquer certificado aqui.
    with urllib.request.urlopen(req) as r:
        raw = r.read()
        return r.status, json.loads(raw) if raw else {}

repo, head = "updash", "feature/docker-builder-mode"
# Reuse open PR if exists
_, opens = api(repo, "GET", "/pulls?state=open&limit=20")
existing = next((p for p in opens if p["head"]["ref"] == head), None)
if existing:
    print("PR #", existing["number"], existing.get("html_url"))
else:
    _, d = api(repo, "POST", "/pulls", {
        "title": "feat(scope): summary",
        "head": head,
        "base": "main",
        "body": "## Why\n…\n\n## What\n- …\n",
    })
    print("PR #", d["number"], d.get("html_url"), "mergeable=", d.get("mergeable"))
```

Title: Conventional Commit style. Body: Why / What / Test plan / deploy notes.

---

## 6. Wait for CI (Gitea Actions)

**Poll jobs, not commit statuses.** A conditional job (`if: startsWith(github.ref, 'refs/tags/v')`)
gets its commit status created when the run is *planned*; when the `if:` rejects it, the job
becomes `skipped` but that status is **never updated** and stays `pending` forever. Any loop that
waits for `pending == 0` over statuses hangs until timeout on a perfectly green pipeline. The jobs
endpoint reports the real `skipped`, so it is the authoritative source.

```python
import time

TERMINAL = ("success", "skipped")
BAD = ("failure", "error", "cancelled")

def wait_ci(repo, pr, timeout_rounds=120, sleep_s=30):
    _, prd = api(repo, "GET", f"/pulls/{pr}")
    head = prd["head"]["sha"]

    # Find the run for this head. PRs emit both a pull_request run and a
    # (usually skipped) push run for the branch — take the pull_request one.
    run = None
    for _ in range(20):
        _, d = api(repo, "GET", "/actions/runs?limit=20")
        runs = d.get("workflow_runs", d) if isinstance(d, dict) else d
        cands = [r for r in runs if r.get("head_sha") == head]
        run = next((r for r in cands if r.get("event") == "pull_request"), None) \
            or next(iter(cands), None)
        if run:
            break
        time.sleep(sleep_s)
    if not run:
        raise SystemExit(f"no Actions run for {head[:7]} — workflow missing on base branch?")

    for i in range(timeout_rounds):
        _, jd = api(repo, "GET", f"/actions/runs/{run['id']}/jobs")
        jobs = jd.get("jobs", jd) if isinstance(jd, dict) else jd
        state = {j["name"]: (j.get("status"), j.get("conclusion")) for j in jobs}
        print(f"[{i}] {state}")

        bad = [n for n, (_, c) in state.items() if c in BAD]
        if bad:
            raise SystemExit(f"CI failed: {bad} (run {run['id']})")
        if state and all(s == "completed" for s, _ in state.values()):
            if all(c in TERMINAL for _, c in state.values()):
                print("CI green")
                return head
            raise SystemExit(f"CI ended non-green: {state}")
        time.sleep(sleep_s)
    raise SystemExit(f"CI timeout (run {run['id']})")
```

### Sizing the timeout

Jobs run **serially on one runner** when the repo has a single registered runner, so wall-clock is
the *sum* of every job, not the longest (timings vary per runner; measure yours).
~48 min, performance ~10 min — over an hour end to end. Defaults above (120 × 30 s = 60 min) still
undershoot that; pass `timeout_rounds` explicitly for mutation-heavy repos, and time the wait from
when the *job* starts, not from the merge.

### Quick check without polling

`GET /commits/{sha}/status` (singular) returns the **combined** state and already discards the
orphan `pending`, so it reads `success` on a green run. Good for a one-shot "is it green?"; it
tells you nothing about *which* job is still running.

### Logs when red

```bash
curl -s -H "Authorization: token $GT" "$API/actions/runs?limit=5"
# then jobs + logs for the failing run (see Gitea UI path or API jobs endpoint)
```

Manual dispatch if CI never starts:

```bash
curl -s -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/actions/workflows/.gitea/workflows/ci.yml/dispatches" \
  -d '{"ref":"<BRANCH>"}'
```

> Runs with `branch=None` / empty commit → workflow YAML missing/broken on base branch.

---

## 7. Approve & merge

```python
# Optional: formal approve — Gitea rejects self-approve (HTTP 422). That is OK.
try:
    api(repo, "POST", f"/pulls/{pr}/reviews", {"event": "APPROVED", "body": "LGTM"})
except Exception as e:
    print("approve skipped:", e)

# Merge — ONLY with explicit user authorization for THIS merge
status, _ = api(repo, "POST", f"/pulls/{pr}/merge", {"Do": "merge"})  # merge|rebase|squash
print("merge", status)  # 200 = ok
```

**Authorization rule:** merging `main` often deploys. Confirm unless the user already said e.g. “pode mergear” / “faz o PR e merge”.

### Ref lag after API merge

API UI is instant; `git fetch` may still see old `main` for a few seconds:

```bash
for i in $(seq 1 30); do
  S=$(git ls-remote origin refs/heads/main | awk '{print substr($1,1,7)}')
  AS=$(curl -s -H "Authorization: token $GT" "$API/branches/main" \
    | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['id'][:7])")
  [ "$S" = "$AS" ] && break
  sleep 4
done
```

---

## 8. Gate gotchas (Sonar / SBOM / Trivy)

### Docker mount path (Actions runners / docker.sock)

If a runner is a container with docker.sock and does `docker run -v "$PWD":/x`, the path must exist on the **host** or scanners see an empty tree (false green). Prefer project workflows that already bind the correct host path; do not invent Jenkins-home paths.

### Sonar preview (optional local)

```bash
[ -n "$CRED" ] && ST=$(grep -m1 'SonarQube token:' "$CRED" | sed 's/.*token: *//' | tr -d ' `')   # $CRED from section 1
[ -n "${ST:-}" ] || echo "ERROR: SonarQube token not found in credentials.md" >&2
# Prefer project scripts/sonar-ephemeral.sh when present
```

Real gate after CI: your SonarQube instance (`$SONAR_URL`; typically on the LAN). Typical: `new_coverage ≥ 80`, `new_violations = 0`.

### Trivy

Fails on **CRITICAL** only; use `TRIVY_INSECURE=true` for HTTP registry.

---

## 9. Anti-patterns

- **Do** declare green from `/actions/runs/{id}/jobs`, never from `/commits/{sha}/statuses` (§6).
- **Do** treat a self-approve 422 as normal; merge still works when authorized.
- **Do** scrub tokens from git remotes after push.
- After changing **ai-standards** hooks, `git pull` on `~/.config/ai-standards` so `core.hooksPath` picks up the new pre-push.

---

## Related

- Git workflow: `core/30-git-workflow.md`
- Tests / coverage: `core/50-testes.md`, `stacks/go.md`
- Hook skip rules: `git-hooks/_lib.sh` (`ais_handle_skip`)
- CI scaffolding: the deployment's scaffold skill (private overlay) if installed — **ignore Jenkins steps**; prefer Gitea Actions
)
