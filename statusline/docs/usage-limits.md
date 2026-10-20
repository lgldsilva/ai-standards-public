# Provider usage limits

The status line can show how much of the current provider's plan quota is consumed (for example a 5-hour or weekly window) and the remaining balance. The shared implementation lives in `statusline/usage/`: the `ai-usage` CLI, `lib/` (resolver, renderer, native mapping, cache) and `providers/` (one adapter per provider). It needs only bash, curl and jq.

## What is shown

```
⏳ 5h 23% ↻2h13 · sem 41% ↻3d4h   💰 $12.34
```

- `⏳ 5h 23%`: consumed share of each window. The cache stores `remaining_pct`; the segment shows `100 - remaining_pct`, clamped to 0 to 100. Every window shows its own reset time: `↻45m` under an hour, `↻2h13` under a day, `↻3d4h` otherwise (`↻3d` when the hours are zero).
- `💰 $12.34`: remaining balance. USD shows as `$`, CNY as `¥`, other currencies as `<amount> <CUR>`.
- Each window is coloured by consumption pace. `used = 1 - remaining/100`; `elapsed` is the fraction of the window already gone, from `window_s` (window length in seconds, optional in the cache) and `resets_at`. `used/elapsed` at or below `AI_USAGE_PACE_OK` (default `0.85`) is green (within budget), up to `1.0` is amber (on pace), above `1.0` is red (will run out before it renews). In the first 5% of a window the colour is green, or amber if more than half is already used. With 0% remaining the window is always red. Without `window_s` or `resets_at` the colour falls back to the remaining percentage (red below 20% remaining, amber below 50% remaining, green otherwise). The balance always uses its own colour.
- Plain output (`--plain`) has no colour, so a red window gets `⚠` right after its percentage (`sem 88%⚠ ↻3d`, a window with 12% remaining). Green and amber windows get nothing. The OpenCode footer uses the colour form (`⏳ 5h 23% ↻2h13 · sem 41%`, `💰 $12.34`).
- `~` at the end: the most recent refresh failed, so the values are the last successful ones. Age alone does not add the marker.
- Windows whose reset time has passed are dropped from the display.

Window labels: `5h`, `sem` (weekly), `dia` (daily), `mês` (monthly), `gasto` (Claude spend limit), `mcp` (Z.ai tool quota), `cota` (unnamed window), `kWh` (Neuralwatt subscription energy), `sessão` (Ollama legacy session), `limite` (Neuralwatt key limit with an unrecognised period), or `<n>h` / `<n>d` for other durations.

The segment is appended to the usage group of the command renderers (`ctx | cost | cache | usage`). This cache TTL is unrelated to the prompt-cache TTL described in [README.md](~/.config/ai-standards/statusline/README.md).

## Source priority

Cheapest source first:

1. **Native**: data already in the harness payload (Claude Code `rate_limits`, Antigravity `quota`). Read on every render, no network. When it is present, the resolver and cache are not used.
2. **Passive**: rate-limit headers from responses the harness already received, sent to `ai-usage ingest` (currently pi only). No extra request.
3. **Active**: the provider's usage endpoint, called with the harness's own credential. When the cache is older than its TTL, `ai-usage` starts a detached background refresh (`nohup`, guarded by a lock). Rendering never waits for the network; it shows whatever the cache holds.

## Per-harness sources

| Harness | Source | Notes |
|---|---|---|
| Claude Code | Native `rate_limits` (Pro/Max); otherwise the Claude adapter | An `ANTHROPIC_BASE_URL` pointing at a known provider host selects that provider's adapter instead. See [claude-code.md](~/.config/ai-standards/statusline/docs/claude-code.md). |
| Antigravity CLI | Native `quota` buckets | The payload's account email is never read or shown. No adapter. |
| Codex CLI | Native footer items `five-hour-limit`, `weekly-limit` | Codex draws them itself; the shared segment is not used. The Codex adapter serves pi's OAuth route. |
| Copilot CLI | Native `footer.showQuota` plus the Copilot adapter in the segment | `showQuota` is set only when the key is absent. Token-billed accounts show nothing. |
| Gemini CLI | Native footer `quota` item | Part of Gemini's derived default footer when `ui.footer.items` is unset; sync writes nothing. |
| Grok CLI | xAI adapter | SuperGrok weekly window (`sem`); balance only through the management-API fallback. See [grok-cli.md](~/.config/ai-standards/statusline/docs/grok-cli.md). |
| Kimi Code | Kimi adapter | Pending; empty for now. |
| pi | Passive headers plus the active route (provider, base URL, OAuth or API key) | Headers go to `ai-usage ingest`; the route picks the adapter. |
| Cursor CLI | Cursor adapter | Monthly plan percentage. |
| Qwen Code | None | No adapter. Shows only if `AI_STATUSLINE_USAGE_PROVIDER` names a supported provider. |
| OpenCode v2 | Plugin calls `ai-usage resolve`, then `get --json` | Asynchronous, 2 s timeout, on model change and every 60 s. Render reads only the result. |
| Crush, Kilo, ZCode | Not supported | No documented status line interface. |

## Provider resolution

`usage_resolve` checks, in order: `AI_STATUSLINE_USAGE_PROVIDER` (`off` disables; any other value forces that provider), the payload provider (`model.provider`), a `provider/model` prefix, the host of `model.base_url`, the host of `ANTHROPIC_BASE_URL` or `OPENAI_BASE_URL`, and finally the harness default. An explicit provider, or a host with no adapter, stops the search rather than guessing another provider. Codex with API-key auth is skipped, since API keys have no subscription quota.

Only the resolved provider is queried. There is no fan-out.

## Providers

| id | Aliases | Endpoint | Credentials, in order | Kind | Status |
|---|---|---|---|---|---|
| `zai` | `zai-coding-plan`, `z-ai`, `zhipu` | `GET https://api.z.ai/api/monitor/usage/quota/limit` | Harness file (`.zai.key` in pi's or OpenCode's `auth.json`, matching the harness), `ZAI_API_KEY`, `Z_AI_API_KEY`, then the pi and OpenCode files | windows | Undocumented |
| `kimi` | `kimi-coding`, `kimi-for-coding`, `kimi-code`, `moonshot-coding` | Pending | Pending | - | Pending |
| `deepseek` | - | `GET https://api.deepseek.com/user/balance` | Harness file (`.deepseek.key`), `DEEPSEEK_API_KEY`, then the pi and OpenCode files | balance | [Official](https://api-docs.deepseek.com/api/get-user-balance) |
| `openrouter` | - | `GET https://openrouter.ai/api/v1/credits` (credits minus usage); fallback `GET https://openrouter.ai/api/v1/key` | Harness file (`.openrouter.key`), `OPENROUTER_API_KEY`, then the pi and OpenCode files | balance | Official: [`/key`](https://openrouter.ai/docs/api-reference/limits); `/credits` not on that page, unverified |
| `claude` | `anthropic` | `GET https://api.anthropic.com/api/oauth/usage` with `anthropic-beta: oauth-2025-04-20` | pi `.anthropic` OAuth (only when the harness is pi), then `~/.claude/.credentials.json` (`CLAUDE_CONFIG_DIR`), or the macOS Keychain item `Claude Code-credentials` | windows | Undocumented |
| `codex` | `openai`, `openai-codex`, `chatgpt` | Local `rollout-*.jsonl` under `$CODEX_HOME/sessions` (last 8 days), else `GET https://chatgpt.com/backend-api/wham/usage` | pi `openai-codex` (pi harness only), then `$CODEX_HOME/auth.json` (default `~/.codex`) | windows | Undocumented |
| `copilot` | `github-copilot` | `GET https://api.github.com/copilot_internal/user` | First that answers: `~/.copilot/config.json` tokens, `~/.config/github-copilot/apps.json`, pi and OpenCode `github-copilot.refresh`, `GH_TOKEN` or `GITHUB_TOKEN`, `gh auth token` | windows | Undocumented |
| `cursor` | `cursor-acp` | `GET https://cursor.com/api/usage-summary` with a session cookie, checked first against `https://cursor.com/api/auth/me` | `~/.config/cursor/auth.json` `accessToken` (`XDG_CONFIG_HOME`), then Cursor's `state.vscdb` (needs `sqlite3`) | windows | Undocumented |
| `opencode-go` | - | `GET https://opencode.ai/zen/go/v1/usage` with Bearer auth (rolling 5 h, weekly, monthly) | Harness file (`opencode-go` in pi's or OpenCode's `auth.json`, matching the harness), `OPENCODE_GO_API_KEY`, then the pi and OpenCode files. Not `OPENCODE_API_KEY`: the Zen key gets 403 | windows | Undocumented |
| `ollama-cloud` | - (host `ollama.com`) | `GET https://ollama.com/api/balance` with Bearer auth | Harness file (`ollama-cloud` in pi's or OpenCode's `auth.json`), `OLLAMA_CLOUD_API_KEY`, `OLLAMA_API_KEY`, then the pi and OpenCode files | windows, balance | [Official](https://docs.ollama.com/api/balance) |
| `deepinfra` | - (host `api.deepinfra.com`) | `GET https://api.deepinfra.com/payment/checklist` (balance, limit) and `GET /payment/usage?from=current` (monthly spend) | Harness file (`.deepinfra.key` in pi's or OpenCode's `auth.json`), `DEEPINFRA_API_KEY`, `DEEPINFRA_TOKEN`, then the OpenCode and pi files | balance | Official: [checklist](https://docs.deepinfra.com/api-reference/billing/get-checklist.md), [usage](https://docs.deepinfra.com/api-reference/billing/usage.md); see Limitations |
| `neuralwatt` | - (host `api.neuralwatt.com`) | `GET https://api.neuralwatt.com/v1/quota` with Bearer auth | Harness file (`.neuralwatt.key` in pi's or OpenCode's `auth.json`), `NEURALWATT_API_KEY`, then the OpenCode and pi files | balance, kWh and key limit | Undocumented |

Official endpoints exist for DeepSeek, OpenRouter (`/key`), Ollama Cloud and DeepInfra. The rest rely on endpoints the vendors do not document and may change them without notice. A changed response makes the refresh fail, and the last good values stay on screen with `~`.

### Connected providers without a usage API

These have no usable usage endpoint for an API key, so the status line shows nothing for them:

- **OpenCode Zen** (`opencode`): balance only in the console. Not an alias, and the Zen base URL `https://opencode.ai/zen/v1` resolves to nothing.
- **Groq**: balance only in the console, behind session cookies.
- **Alibaba Coding Plan** and **qwen-token-plan**: console login or cookies. An API key gets `ConsoleNeedLogin`.
- **Xiaomi MiMo**: cookies only.
- **NVIDIA NIM**: no balance endpoint.
- **Meta Muse Spark**: no usage API.
- **Google Gemini API key**: no quota API. The Gemini CLI OAuth quota API was closed to individual accounts on 2026-06-18.
- **Fireworks AI**: the account endpoint returned 412 for this account. Unverified.
- **Kimi**: the usages endpoint returns `{}` for the API key. It needs a Kimi Code OAuth re-login (see Limitations).
- **Local Ollama** (`ollama`): no limits. Not an alias, since it is the local server, not Ollama Cloud.

## Cache

- Location: `${XDG_CACHE_HOME:-~/.cache}/ai-standards/usage/<provider>.json`, or `<provider>@<tag>.json` when the harness uses its own credential (for example `claude@pi.json` for pi's Anthropic OAuth), so two accounts never share a file. Override with `AI_USAGE_CACHE_DIR`.
- `fetched_at` is the last attempt; `data_at` is when the shown data was last fetched successfully. After an error, old data stays visible with `~` for up to `AI_USAGE_MAX_STALE` seconds (default 3600), then the segment hides.
- One refresh at a time per cache file: the renderer takes the lock before spawning the background refresh, and the refresh re-checks staleness under the lock.
- Permissions: directory `0700`, files `0600`. Writes go to a temporary file that is then renamed, so readers never see a partial file.
- Lock: `<provider>.lock` directory. A lock older than 60 s is treated as abandoned.
- Content: schema v1 (`provider`, `source`, `fetched_at`, `ok`, `error`, `plan`, `windows[]`, `balance`). No tokens.
- TTLs: windows 120 s, balance 300 s, errors 300 s. When a provider returns both, the shorter TTL applies.
- Errors (`nocred`, `http`, `parse`) are stored with `ok: false` and retried after 300 s, keeping the previous good data.

**Sandbox caveat:** if a harness sandbox makes `~/.cache` read-only, the refresh cannot write its cache or lock, and the segment stays empty. Set `AI_USAGE_CACHE_DIR` to a writable path.

## Environment variables

| Variable | Effect |
|---|---|
| `AI_STATUSLINE_USAGE_PROVIDER` | Forces a provider id or alias. `off` hides the segment, including native data. |
| `AI_USAGE_CACHE_DIR` | Cache directory (default above). |
| `AI_USAGE_TTL_WINDOWS`, `AI_USAGE_TTL_BALANCE`, `AI_USAGE_TTL_ERROR` | TTLs in seconds (defaults 120, 300, 300). |
| `AI_USAGE_HTTP_TIMEOUT` | Per-request curl timeout in seconds (default 5). |
| `AI_USAGE_MAX_STALE` | Seconds old data may still be shown after errors (default 3600). |
| `AI_USAGE_PACE_OK` | Pace ratio (used/elapsed) at or below which a window is green (default 0.85). |
| `AI_STANDARDS_HOME` | Repository root that contains `statusline/usage/` (default `~/.config/ai-standards`). |
| `AI_USAGE_PROVIDERS_DIR` | Extra provider directory, searched first. `AI_USAGE_PROVIDERS_STRICT=1` limits lookup to it. |
| `ZAI_API_KEY`, `Z_AI_API_KEY`, `DEEPSEEK_API_KEY`, `OPENROUTER_API_KEY`, `OPENCODE_GO_API_KEY`, `OLLAMA_CLOUD_API_KEY`, `OLLAMA_API_KEY`, `DEEPINFRA_API_KEY`, `DEEPINFRA_TOKEN`, `NEURALWATT_API_KEY`, `GH_TOKEN`, `GITHUB_TOKEN`, `XAI_MANAGEMENT_KEY`, `XAI_TEAM_ID` | Credentials, read only. |
| `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `GROK_HOME`, `XDG_CONFIG_HOME` | Relocate the harness credential files. |

## Security

- Tokens are read from credential files or the environment and are never written to the cache, logged, or placed in a process argument list. Headers travel on curl's stdin (`-H @-`).
- No OAuth refresh, and nothing is written to a credential file. The harness owns its credentials.
- An expired token counts as absent. Claude, Cursor and xAI (and Codex on pi's account) check the recorded expiry locally, treating tokens within 60 s of expiry as expired so the next credential source is tried. Claude, xAI and Codex on pi's account leave a missing or unreadable expiry to the server. Codex and Copilot send the stored token and rely on the server to reject it. Either way the segment is hidden.
- Rendering never touches the network.

## Limitations

- **Kimi**: no adapter yet. The Kimi usage endpoint returned `{}` for the available API key, and the Kimi Code OAuth token was expired, so the response shape is unverified. It needs a fresh login to validate.
- **xAI (Grok)**: the billing endpoint is reverse-engineered, not an official API, and may change without notice. It reports one window, the SuperGrok weekly period, labelled `sem` from `currentPeriod.type`, and its end is the reset time. The management-API balance is used only when the billing call fails or no billing token is found, and only with `XAI_MANAGEMENT_KEY` and `XAI_TEAM_ID` set. A positive `prepaidBalance` from billing is shown as the balance.
- **Copilot**: accounts on token-based billing have no premium-request quota. The adapter then reports no window, so nothing is shown.
- **OpenRouter**: the balance comes from `/credits`. If that call fails, `/key` supplies `limit_remaining`, but only when the key has a limit. Unlimited keys show no balance.
- **Cursor**: uses the headline `totalPercentUsed` of the plan. On-demand and team spend are ignored.
- **Z.ai**: only `api.z.ai` is queried. The resolver recognizes `open.bigmodel.cn`, but no request goes there.
- **DeepInfra**: only the prepaid balance is shown. The docs give `total_cost` in cents and do not state `limit`'s unit, so no monthly-limit percentage is derived. The checklist page also lists no `compute_owed` parameter, although the adapter sends one.
- **OpenCode Go** and **Neuralwatt**: their usage endpoints are not in the vendors' docs. The response shapes come from observed responses (OpenCode Go) and CodexBar's notes (Neuralwatt).
- **Qwen Code**: no provider. Crush, Kilo and ZCode are unsupported.
- **Gemini CLI**: the native `quota` item disappears if the user sets an explicit `ui.footer.items` list without it.

## Adding a provider

Add `providers/<id>.sh` (defining `provider_kind` and `provider_fetch`) and `providers/<id>.jq` under `~/.config/ai-standards/statusline/usage/providers/`. Register the aliases in `usage_alias` in `lib/resolve.sh`, and add a fixture-based test under `tests/usage/`. The contract is in [providers/README.md](~/.config/ai-standards/statusline/usage/providers/README.md).
