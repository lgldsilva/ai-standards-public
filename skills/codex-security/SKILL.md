---
name: codex-security
description: Run OpenAI's codex-security scans (find/validate/fix vulnerabilities) billed to the owner's inference plans instead of an OpenAI key. Use when the user asks to "rodar codex-security", run a security scan on a repo, or pick between the z.ai GLM plan and the Qwen token plan. Covers the qwen profile (works, Responses API) and the zai profile (currently blocked — no Responses API on the endpoint), with keys read silently from the pi agent auth store.
---

# codex-security on the owner's inference plans

[`@openai/codex-security`](https://github.com/openai/codex-security) finds,
validates, and patches vulnerabilities with a Codex runtime. The wrapper
`codex-security-scan.sh` (next to this file) injects a custom provider via
`--codex model_providers.*` overrides and pulls the API key from the pi agent
auth store (`~/.pi/agent/auth.json`) **without ever printing it**.

## Prerequisites

- Node.js 22.13+ (22.x/24.x/26.x) and Python 3.10+ — both present on macbookpro.
- A pi auth store with the provider key (`~/.pi/agent/auth.json`, mode 600).
  The wrapper reads only the `key` field of the chosen provider.
- No global install: everything runs through `npx --yes @openai/codex-security`.

## Quick commands

```bash
W=~/.config/ai-standards/skills/codex-security/codex-security-scan.sh

# default profile: qwen (qwen3.8-max-preview, effort high)
"$W" .                                   # scan the current repo
"$W" qwen . --path src --json            # explicit profile + passthrough args
"$W" qwen . --diff origin/main --fail-on-severity high
CODEX_SEC_MODEL=qwen3.8-max "$W" qwen .  # model override
"$W" qwen . --dry-run                    # validate wiring, no network/model call
```

Every `codex-security scan` flag passes through (`--path`, `--diff`,
`--working-tree`, `--output-dir`, `--fail-on-severity`, `--codex`, …).
`--model`/`--effort` passed explicitly win over the profile defaults.

## Profiles

| Profile | Plan / endpoint | Default model | Status |
|---|---|---|---|
| `qwen` | Qwen token plan (`token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1`) | `qwen3.8-max-preview` | **works** — endpoint implements the OpenAI Responses API (probed 200 for `qwen3.8-max` and `qwen3.8-max-preview`) |
| `zai` | z.ai coding plan (`api.z.ai/api/coding/paas/v4`) | `glm-5.2` | **blocked** — endpoint answers 404 on `/responses`, and the Codex runtime bundled with codex-security ≥0.1.4 rejects `wire_api = "chat"` |

The zai block is empirical (2026-08-08): GLM-5.2 answers 200 on
`/chat/completions` (both on z.ai direct and on the Qwen token plan), but the
token plan rejects `glm-5.2` on `/responses` (400 "Unsupported model"), so no
credential currently reaches GLM-5.2 through codex-security. The wrapper exits
2 with this explanation; `CODEX_SEC_ZAI_FORCE=1` retries it anyway in case
z.ai ships a Responses API.

## Gotchas

- `--max-cost` is **unavailable for custom models** ("cost limit is not
  available for the configured model") — bound scope instead: `--path`,
  `--diff`, or a small checkout. Even a narrow scope is expensive: the 2026-08-08
  smoke scan of a single `Makefile` burned ~7.9 M input tokens (97% cached) in
  25 min of multi-agent discovery, so prefer `--diff` for routine use.
- Scanning a **symlinked path or git worktree** can end with partial coverage
  (exit 2): the coverage receipts reject non-regular files
  ("expected a regular non-symlink file"). Run from a plain checkout for full
  coverage; treat exit 2 as "incomplete", not as a clean pass.
- "Authentication: stored Codex credentials" in the progress log is the
  ambient Codex sign-in notice; the custom provider key still comes from the
  wrapper's environment (`env_key` mechanism). Scan credentials are never
  persisted by this flow.
- Scan state/history lands in `~/.codex/state/plugins/codex-security/`
  (override with `CODEX_SECURITY_STATE_DIR`); output dirs must live outside
  the scanned worktree and be `chmod 700`.
- Exit codes: `0` pass/report-only, `1` policy violation, `2` invalid input /
  incomplete coverage / runtime error, `130` Ctrl-C. Do not mask them with
  `|| true`; capture the code explicitly when chaining.
- Results contain source excerpts — keep reports outside the repo and private.

## Full CLI reference

`npx @openai/codex-security scan --help`, `… scans list`, `… export
--export-format sarif|csv|json`, `… validate`, `… patch`, and the npm README:
<https://www.npmjs.com/package/@openai/codex-security>
