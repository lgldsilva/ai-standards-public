---
name: gitea-pr
description: Create, review, approve, and merge Pull Requests on the self-hosted Gitea instance (homeserver.lan), including pre-push validation, CI monitoring (Gitea Actions or Jenkins), and gate verification. Multi-language (Go, Node, Java, Rust). Use when the user asks to open/approve/merge a PR, review open PRs, validate gates before pushing, or follow the PR workflow on a project hosted on their Gitea.
---

# Gitea PR — homelab workflow

Projects live on a **self-hosted Gitea** (`gitea.homeserver.lan`). No `gh`/Gitea plugin — everything via **REST API** (curl). No direct commits to `main`: **always PR**.

## Prerequisites

```bash
# Token (from homelab credentials file)
GT=$(grep -m1 'Gitea API token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')
```

| Context | API Base |
|---|---|
| From Mac/dev | `https://gitea.homeserver.lan/api/v1/repos/owner/<REPO>` (use `-sk` for self-signed cert) |
| From Jenkins container | `http://203.0.113.10:3000/api/v1/repos/owner/<REPO>` (WireGuard IP, no DNS resolution) |

> **Before pushing**: run the centralized validation script — see `core/30-git-workflow.md` and `scripts/validate.sh`.

## Branch & PR Flow

### Branch naming

```bash
git checkout -b <type>/<slug> main      # e.g. fix/upload-size, ci/cdxgen-pin
```

### Commit conventions

See `core/30-git-workflow.md`. Conventional Commits required.

### Create PR

```bash
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' "$API/pulls" \
  -d '{"title":"type(scope): summary","head":"<type>/<slug>","base":"main","body":"What changes and why."}' \
  | python3 -c "import json,sys;d=json.load(sys.stdin);print('PR #'+str(d.get('number')), '| mergeable=', d.get('mergeable'))"
```

### Review open PRs

```bash
# List
curl -sk -H "Authorization: token $GT" "$API/pulls?state=open&limit=50" \
  | python3 -c "import json,sys;[print(f\"#{p['number']} {p['title']} | {p['head']['ref']}->{p['base']['ref']} mergeable={p.get('mergeable')}\") for p in json.load(sys.stdin)]"

# Fetch PR branch locally and review diff
git fetch gitea 'refs/pull/<N>/head:pr<N>'
git diff --stat main...pr<N>
git diff main...pr<N>
```

For deep review of large PRs, launch parallel review agents (Agent tool, one per PR, with `isolation: worktree`) covering: correctness, **security** (path traversal/SSRF/injection/auth), project conventions (see AGENTS.md/CLAUDE.md), and running the test suite. Request a VERDICT + findings with `file:line` and severity.

### Approve & merge

```bash
# Approve (optional formal review)
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/pulls/<N>/reviews" -d '{"event":"APPROVED","body":"LGTM"}'

# Merge (Do: "merge" | "rebase" | "squash")
curl -sk -X POST -H "Authorization: token $GT" -H 'Content-Type: application/json' \
  "$API/pulls/<N>/merge" -d '{"Do":"merge"}' -w '\n[HTTP %{http_code}]\n'    # 200 = ok
```

> **Authorization**: merging to `main` triggers production deploy. The auto-mode classifier blocks autonomous merge unless the user explicitly authorized *that* merge. Confirm first, unless they already said "you can merge."

### ⚠️ Gotcha: ref propagation lag after API merge

**API merge updates the Gitea DB/web immediately, but the `refs/heads/main` ref on the git transport propagates with a delay** (seconds). If you trigger the Jenkins build immediately, it fetches the **old** commit (stale checkout → builds/deploys wrong code).

**Always wait for ref propagation before triggering the build:**

```bash
for i in $(seq 1 30); do
  S=$(git ls-remote gitea refs/heads/main | awk '{print substr($1,1,7)}')
  AS=$(curl -sk -H "Authorization: token $GT" "$API/branches/main" | python3 -c "import json,sys;print(json.load(sys.stdin)['commit']['id'][:7])")
  [ "$S" = "$AS" ] && break; sleep 4
done
git pull gitea main
```

Related: the Jenkins job should NOT use **lightweight checkout** (`<lightweight>false</lightweight>` in config.xml) — lightweight serves the Jenkinsfile via a cached shortcut and worsens staleness.

## CI Monitoring

### Gitea Actions — status check polling

```bash
HEAD=$(curl -sk -H "Authorization: token $GT" "$API/pulls/<N>" \
  | python3 -c "import json,sys;print(json.load(sys.stdin)['head']['sha'])")

for i in $(seq 1 30); do
  sleep 15
  STATUSES=$(curl -sk -H "Authorization: token $GT" "$API/commits/$HEAD/statuses")
  S=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')=='success']))")
  F=$(echo "$STATUSES" | python3 -c "import json,sys;s=json.load(sys.stdin);print(len([x for x in s if x.get('status')in('failure','error')]))")
  T=$(echo "$STATUSES" | python3 -c "import json,sys;print(len(json.load(sys.stdin)))")
  echo "[$i] S=$S F=$F T=$T"
  [ "$F" -gt 0 ] && echo "❌ Failed!" && \
    echo "$STATUSES" | python3 -c "import json,sys
for s in json.load(sys.stdin):
    if s.get('status')in('failure','error'):print(f\"  ❌ {s.get('context')}: {s.get('description')}\")" && break
  [ "$T" -gt 0 ] && [ "$S" -eq "$T" ] && echo "✅ ALL GREEN!" && break
done
```

### Gitea Actions — logs & manual dispatch

```bash
# List runs
curl -sk -H "Authorization: token $GT" "$API/actions/runs?page=1&limit=10" \
  | python3 -c "import json,sys
for r in json.load(sys.stdin).get('workflow_runs',[]):
    print(f\"ID={r.get('id')} conclusion={r.get('conclusion')}\")"

# List jobs for a run
curl -sk -H "Authorization: token $GT" "$API/actions/runs/<RUN_ID>/jobs" \
  | python3 -c "import json,sys
for j in json.load(sys.stdin).get('jobs',[]):
    print(f\"  job={j.get('id')} conclusion={j.get('conclusion')} name={j.get('name')}\")"

# Full log for a job
curl -sk -H "Authorization: token $GT" \
  "https://gitea.homeserver.lan/owner/<REPO>/actions/runs/<RUN_ID>/jobs/<JOB_ID>/logs" \
  | grep -E "FAIL|ERROR|exit|Error" | head -30

# Manual workflow dispatch (if CI doesn't auto-trigger)
curl -sk -X POST -H "Authorization: token $GT" \
  -H "Content-Type: application/json" \
  "$API/actions/workflows/.gitea/workflows/ci.yml/dispatches" \
  -d '{"ref":"<BRANCH>"}'
```

> ⚠️ Gotcha: runs with `branch=None` and empty commit indicate the workflow couldn't parse — check that `.gitea/workflows/*.yml` exists on the base branch (main) and has valid YAML.

### Jenkins trigger (projects using legacy CI)

```bash
J=https://jenkins.homeserver.lan; JC='admin:<password>'; CJ=/tmp/jc
CRUMB=$(curl -sk -u "$JC" -c "$CJ" "$J/crumbIssuer/api/json" | python3 -c "import json,sys;print(json.load(sys.stdin)['crumb'])")
curl -sk -u "$JC" -b "$CJ" -H "Jenkins-Crumb: $CRUMB" -X POST "$J/job/<project>/build" -w 'trigger %{http_code}\n'
```

Verify the **real commit** in the console and stages — see skill `homelab-ci-watch` for deep Jenkins monitoring, abort, and per-stage log retrieval.

## Gate Validation Gotchas

The centralized validation workflow is covered in `core/30-git-workflow.md` and `scripts/validate.sh`. Below are Gitea-specific gotchas not documented elsewhere.

### ⚠️ Docker-in-docker mount (invalidates gates)

When Jenkins runs **inside a container** with docker.sock mounted, a stage doing `docker run -v "$PWD":/x` (Sonar, cdxgen, any scanner) resolves `$PWD` (`/var/jenkins_home/...`) through the **host daemon** — where that path is empty. Silent result: **the scanner analyzes nothing and the gate passes falsely**.

Diagnosis (from inside the Jenkins container):

```bash
docker exec jenkins sh -c 'docker run --rm -v /var/jenkins_home/workspace/<job>:/x alpine ls /x | wc -l'  # ~0 = broken
```

Fix: translate to the HOST path (the real bind mount of jenkins_home) before `-v`:

```bash
HOST_WS=$(printf '%s' "$PWD" | sed 's#^/var/jenkins_home#/home/owner/docker/jenkins/data#')
docker run ... -v "$HOST_WS":/usr/src ...
```

NOT affected by `agent { docker {...} }` (the plugin maps correctly) or Trivy (pulls from registry).

### SonarQube CE — ephemeral preview & real gate

Run a local preview (any language) to check quality before push:

```bash
ST=$(grep -m1 'SonarQube token:' /Volumes/owner/private-infra/credentials.md | sed 's/.*token: *//' | tr -d ' `')
PROJECT_KEY="<repo>-preview-$(date +%s)"
sonar-scanner \
  -Dsonar.host.url=https://sonar.homeserver.lan -Dsonar.token=$ST \
  -Dsonar.projectKey=$PROJECT_KEY -Dsonar.sources=. \
  -Dsonar.coverage.exclusions='cmd/**,deploy/**,web/**' \
  -Dsonar.qualitygate.wait=true

# Delete preview project afterward
curl -sk -u "admin:$ST" "https://sonar.homeserver.lan/api/projects/delete?project=$PROJECT_KEY"
```

To verify the **real Sonar gate** after CI build, consult from **inside the network** (oracle-desktop) — no route from Mac to `203.0.113.143.x`:

```bash
SONAR=http://203.0.113.10:9100; SA='admin:<password>'
ssh oracle-desktop "curl -s -u '$SA' '$SONAR/api/qualitygates/project_status?projectKey=<KEY>'" | python3 -c "
import json,sys; ps=json.load(sys.stdin)['projectStatus']; print('GATE:',ps['status'])
[print(f\"  [{c['status']}] {c['metricKey']}: {c.get('actualValue')} {c.get('comparator')} {c.get('errorThreshold')}\") for c in ps['conditions']]"
```

Typical gate: `new_coverage ≥ 80`, `new_violations = 0`, `new_duplicated_lines_density ≤ 3`.

### SBOM → Dependency-Track

cdxgen `:latest` (v24) has "SECURE MODE" and recursive `-r` sweeps `node_modules`/`.git` — run on **clean tree** and mount via host path:

```bash
HOST_WS=$(printf '%s' "$PWD" | sed 's#^/var/jenkins_home#/home/owner/docker/jenkins/data#')
rm -rf .cdx-src && mkdir -p .cdx-src && git archive --format=tar HEAD | tar -x -C .cdx-src
docker run --rm --user 0 -v "$HOST_WS/.cdx-src":/src -w /src ghcr.io/cyclonedx/cdxgen:latest --spec-version 1.6 -r -o /src/bom.json . || true
[ -s .cdx-src/bom.json ] || echo "Empty BOM — cdxgen failed"
```

Upload: `PUT $DT_API/api/v1/bom` with `{"projectName","projectVersion","autoCreate":true,"bom":"<base64>"}` after login (`POST /api/v1/user/login`).

### Trivy

Pulls from registry (not affected by mount). Reports HIGH+CRITICAL (informational) and **fails on CRITICAL only** (`--severity CRITICAL --exit-code 1`). Use `-e TRIVY_INSECURE=true` for HTTP registry, `--platform linux/amd64`.
