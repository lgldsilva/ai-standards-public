#!/usr/bin/env bash
# test-statusline.sh — validação dos scripts de statusline do ai-standards.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SL_CMD="$DIR/../statusline/statusline-command.sh"
SL_CURSOR="$DIR/../statusline/statusline-cursor.sh"

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
FAILED=0

# Segmento de cota (ai-usage): cache temporário, sem refresh em background, sem rede,
# ai-usage real deste worktree. Env do usuário que mudaria o resolver é limpa.
ROOT="$(cd "$DIR/.." && pwd)"
USAGE_T=$(mktemp -d "$(d=${TMPDIR:-/tmp}; echo "${d%/}")/sl-usage.XXXXXX")
trap 'rm -rf "$USAGE_T"' EXIT
export AI_STANDARDS_HOME="$ROOT" AI_USAGE_CACHE_DIR="$USAGE_T/cache" AI_USAGE_NO_BG=1
unset AI_STATUSLINE_USAGE_PROVIDER ANTHROPIC_BASE_URL OPENAI_BASE_URL AI_STATUSLINE_MAX_LINES
# Largura desconhecida = uma linha completa (o layout tem testes próprios abaixo).
export AI_STATUSLINE_COLUMNS=0
NOW_EPOCH=$(date +%s)

# Test 1: Long session token accounting (context occupancy vs cumulative)
out=$(cat << 'JSON' | bash "$SL_CMD"
{
  "model": { "id": "claude-3-7-sonnet", "display_name": "Claude 3.7 Sonnet" },
  "workspace": { "current_dir": "/Users/tester" },
  "context_window": {
    "context_window_size": 200000,
    "total_input_tokens": 450000,
    "total_output_tokens": 35000,
    "used_percentage": 28.5,
    "remaining_percentage": 71.5
  },
  "cost": {
    "total_cost_usd": 1.825
  }
}
JSON
)
if echo "$out" | grep -q "29%" && echo "$out" | grep -q "57k/200k, 143k left" && echo "$out" | grep -q '\$1.83'; then
  pass "statusline-command: long session math (57k in-ctx / 200k max / 143k left, cost \$1.83)"
else
  fail "statusline-command: long session math failed (got: $out)"
fi

# Test 2: Gemini 1M context & micro-cost precision
out=$(cat << 'JSON' | bash "$SL_CMD"
{
  "model": { "id": "gemini-2.5-flash", "display_name": "Gemini 2.5 Flash" },
  "workspace": { "current_dir": "/Users/tester/repo" },
  "context_window": {
    "context_window_size": 1048576,
    "total_input_tokens": 85000,
    "total_output_tokens": 4200,
    "used_percentage": 4.8,
    "remaining_percentage": 95.2
  },
  "cost": {
    "total_cost_usd": 0.0042
  }
}
JSON
)
if echo "$out" | grep -q "5%" && echo "$out" | grep -q "50k/1M, 998k left" && echo "$out" | grep -q '\$0.004'; then
  pass "statusline-command: Gemini 1M context & micro-cost \$0.004"
else
  fail "statusline-command: Gemini 1M / micro-cost failed (got: $out)"
fi

# Test 3: Cursor CLI statusline
out=$(cat << 'JSON' | bash "$SL_CURSOR"
{
  "session_id": "abc123",
  "session_name": "feat-statusline",
  "cwd": "/Users/tester",
  "autorun": true,
  "model": {
    "id": "claude-3-7-sonnet",
    "display_name": "Claude 3.7 Sonnet",
    "param_summary": "(Thinking)",
    "max_mode": true
  },
  "workspace": {
    "current_dir": "/Users/tester"
  },
  "context_window": {
    "context_window_size": 200000,
    "used_percentage": 25.4
  },
  "cost": {
    "total_cost_usd": 0.42
  },
  "cache": { "ttl": "1h" },
  "vim": {
    "mode": "NORMAL"
  },
  "worktree": {
    "name": "refactor-status"
  }
}
JSON
)
if echo "$out" | grep -q "(Thinking)" && echo "$out" | grep -q "25%" && echo "$out" | grep -q "51k/200k, 149k left" && echo "$out" | grep -q '\$0.42' && echo "$out" | grep -q 'cache 1h'; then
  pass "statusline-cursor: metadata + token accounting + cost"
else
  fail "statusline-cursor: failed (got: $out)"
fi

# Test 4: Current usage precedence when present
out=$(cat << 'JSON' | bash "$SL_CMD"
{
  "model": { "id": "claude-3-7-sonnet", "display_name": "Claude 3.7 Sonnet" },
  "workspace": { "current_dir": "/Users/tester" },
  "context_window": {
    "context_window_size": 200000,
    "total_input_tokens": 100000,
    "total_output_tokens": 5000,
    "used_percentage": null,
    "current_usage": {
      "input_tokens": 15000,
      "cache_creation_input_tokens": 0,
      "cache_read_input_tokens": 25000,
      "output_tokens": 2000
    }
  }
}
JSON
)
if echo "$out" | grep -q "20%" && echo "$out" | grep -q "40k/200k, 160k left"; then
  pass "statusline-command: current_usage precedence (40k in-ctx / 20%)"
else
  fail "statusline-command: current_usage precedence failed (got: $out)"
fi

# Test 5: Empty and zero inputs resilience
out1=$(echo "" | bash "$SL_CMD")
out2=$(echo "{}" | bash "$SL_CMD")
if [ -z "$out1" ] && [ -n "$out2" ]; then
  pass "statusline-command: handles empty and minimal JSON without crashing"
else
  fail "statusline-command: empty/zero handling failed"
fi

# Test 6: pt_BR locale resilience
out_pt=$(cat << 'JSON' | LC_ALL=pt_BR.UTF-8 LC_NUMERIC=pt_BR.UTF-8 bash "$SL_CMD"
{
  "model": { "id": "claude-3-7-sonnet", "display_name": "Claude 3.7 Sonnet" },
  "workspace": { "current_dir": "/Users/tester" },
  "context_window": {
    "context_window_size": 200000,
    "used_percentage": 28.5
  },
  "cost": {
    "total_cost_usd": 1.825
  }
}
JSON
)
if echo "$out_pt" | grep -q "29%" && echo "$out_pt" | grep -q "57k/200k, 143k left" && echo "$out_pt" | grep -q '\$1.83'; then
  pass "statusline-command: locale safety under LC_ALL=pt_BR.UTF-8"
else
  fail "statusline-command: locale failure (got: $out_pt)"
fi

# Test 7: Caveman isolation — script in dir WITHOUT .caveman-active must NOT show badge
tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/sl-test.XXXXXX")
mkdir -p "$tmpdir/gemini" "$tmpdir/claude"
cp "$SL_CMD" "$tmpdir/gemini/statusline-command.sh"
cp "$SL_CMD" "$tmpdir/claude/statusline-command.sh"
echo "full" > "$tmpdir/claude/.caveman-active"
out_gem=$(cat << 'JSON' | bash "$tmpdir/gemini/statusline-command.sh"
{
  "model": { "id": "gemini-2.5-flash", "display_name": "Gemini 2.5 Flash" },
  "workspace": { "current_dir": "/tmp" },
  "context_window": {
    "context_window_size": 200000,
    "used_percentage": 10
  }
}
JSON
)
if echo "$out_gem" | grep -qi "CAVEMAN"; then
  fail "statusline-command: Caveman badge leaked to Gemini harness dir"
else
  pass "statusline-command: Caveman badge correctly absent in Gemini harness dir"
fi

# Test 8: Caveman isolation — script in dir WITH .caveman-active MUST show badge
out_cl=$(cat << 'JSON' | bash "$tmpdir/claude/statusline-command.sh"
{
  "model": { "id": "claude-3-7-sonnet", "display_name": "Claude 3.7 Sonnet" },
  "workspace": { "current_dir": "/tmp" },
  "context_window": {
    "context_window_size": 200000,
    "used_percentage": 10
  }
}
JSON
)
if echo "$out_cl" | grep -q "CAVEMAN"; then
  pass "statusline-command: Caveman badge correctly shown in Claude harness dir"
else
  fail "statusline-command: Caveman badge missing in Claude harness dir (got: $out_cl)"
fi
rm -rf "$tmpdir"

# Test 9: Grok schema — context_tokens without used_percentage, branch hint outside git
out=$(cat << 'JSON' | bash "$SL_CMD"
{
  "workspace": { "current_dir": "/", "branch": "feat/x" },
  "model": { "display_name": "Grok 4.5" },
  "context_window": { "context_window_size": 256000, "context_tokens": 64000 }
}
JSON
)
if echo "$out" | grep -q "25%" && echo "$out" | grep -q "64k/256k, 192k left" && echo "$out" | grep -q "feat/x"; then
  pass "statusline-command: Grok context_tokens + workspace.branch"
else
  fail "statusline-command: Grok schema failed (got: $out)"
fi

# Test 10: Kimi flat schema — model string, contextUsage ratio, single line
out=$(cat << 'JSON' | bash "$SL_CMD"
{ "model": "kimi-k3", "cwd": "/", "gitBranch": "main", "contextUsage": 0.31,
  "contextTokens": 81000, "maxContextTokens": 262144 }
JSON
)
if echo "$out" | grep -q "kimi-k3" && echo "$out" | grep -q "31%" && echo "$out" | grep -q "81k/262k" && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = "1" ]; then
  pass "statusline-command: Kimi flat schema (string model, ratio usage, 1 line)"
else
  fail "statusline-command: Kimi schema failed (got: $out)"
fi

# Test 11: Copilot — display_name null falls back to model.id, no dangling separator
out=$(cat << 'JSON' | bash "$SL_CMD"
{ "cwd": "/", "workspace": { "current_dir": "/" }, "model": { "id": "gpt-5", "display_name": null },
  "context_window": { "context_window_size": null, "used_percentage": null } }
JSON
)
if echo "$out" | grep -q "gpt-5" && ! printf '%s' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -qE '\|[[:space:]]*$'; then
  pass "statusline-command: Copilot null fields (model.id fallback, no trailing |)"
else
  fail "statusline-command: Copilot null handling failed (got: $out)"
fi

# Test 12: invalid JSON must not crash under set -u
if out=$(echo 'not json' | bash "$SL_CMD" 2>&1) && ! echo "$out" | grep -q "unbound"; then
  pass "statusline-command: invalid JSON degrades gracefully"
else
  fail "statusline-command: invalid JSON crashed (got: $out)"
fi

# Test 13: git probe must not take index.lock (agent may be committing concurrently)
if grep -q -- '--no-optional-locks' "$SL_CMD"; then
  pass "statusline-command: git runs with --no-optional-locks"
else
  fail "statusline-command: git probe may contend for index.lock"
fi

# Test 14: Qwen payload plus configured cache lifetime. Explicit common override
# wins over the payload value, and current_usage supplies exact context tokens.
out=$(cat << 'JSON' | AI_STATUSLINE_CACHE_TTL=1h bash "$SL_CMD"
{
  "model": { "display_name": "qwen3-coder" },
  "workspace": { "current_dir": "/" },
  "git": { "branch": "feature/statusline" },
  "context_window": {
    "context_window_size": 131072,
    "used_percentage": 34.3,
    "current_usage": 45000
  },
  "cache": { "ttl": "5m" }
}
JSON
)
if echo "$out" | grep -q "qwen3-coder" && echo "$out" | grep -q "feature/statusline" && echo "$out" | grep -q "45k/131k, 86k left" && echo "$out" | grep -q 'cache 1h'; then
  pass "statusline-command: Qwen fields + explicit cache TTL override"
else
  fail "statusline-command: Qwen/cache TTL mapping failed (got: $out)"
fi

# Test 15: Claude Code's documented cache setting produces the configured duration.
out=$(cat << 'JSON' | CLAUDE_CODE_PROMPT_CACHE_TTL=1h bash "$SL_CMD"
{"model":{"display_name":"Claude Sonnet"}}
JSON
)
if echo "$out" | grep -q 'cache 1h'; then
  pass "statusline-command: Claude prompt-cache TTL from environment"
else
  fail "statusline-command: Claude prompt-cache TTL missing (got: $out)"
fi

# Test 16: Claude's force-5m variable takes precedence over a configured 1h TTL.
out=$(cat << 'JSON' | CLAUDE_CODE_PROMPT_CACHE_TTL=1h FORCE_PROMPT_CACHING_5M=1 bash "$SL_CMD"
{"model":{"display_name":"Claude Sonnet"}}
JSON
)
if echo "$out" | grep -q 'cache 5m'; then
  pass "statusline-command: force-5m overrides Claude's 1h prompt-cache TTL"
else
  fail "statusline-command: force-5m precedence failed (got: $out)"
fi

# Test 17: a past expires_at is cold even when the payload also carries ttl.
out=$(cat << 'JSON' | AI_STATUSLINE_CACHE_TTL='' CLAUDE_CODE_PROMPT_CACHE_TTL='' ENABLE_PROMPT_CACHING_1H='' FORCE_PROMPT_CACHING_5M='' bash "$SL_CMD"
{
  "model": { "display_name": "Claude Sonnet" },
  "prompt_cache": { "warm": true, "ttl": "1h", "expires_at": 1738429200 }
}
JSON
)
if echo "$out" | grep -q 'cache cold' && ! echo "$out" | grep -q 'cache 1h'; then
  pass "statusline-command: past prompt_cache.expires_at is cold"
else
  fail "statusline-command: past expires_at was not cold (got: $out)"
fi

# Test 17b: remaining time is computed from expires_at, not from ttl.
EXP=$((NOW_EPOCH + 242))
out=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH AI_STATUSLINE_CACHE_TTL='' bash "$SL_CMD"
{
  "model": { "display_name": "Claude Sonnet" },
  "prompt_cache": { "warm": true, "ttl": "1h", "expires_at": $EXP }
}
JSON
)
if echo "$out" | grep -q 'cache 4m02'; then
  pass "statusline-command: countdown from prompt_cache.expires_at"
else
  fail "statusline-command: countdown missing (got: $out)"
fi

# Test 17c: warm=false is cold even when the deadline is still ahead.
out=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH bash "$SL_CMD"
{
  "model": { "display_name": "Claude Sonnet" },
  "prompt_cache": { "warm": false, "ttl": "5m", "expires_at": $EXP }
}
JSON
)
if echo "$out" | grep -q 'cache cold'; then
  pass "statusline-command: warm=false is cold"
else
  fail "statusline-command: warm=false still counted down (got: $out)"
fi

# Test 17d: without expires_at the configured duration is unchanged.
out=$(cat << 'JSON' | AI_STATUSLINE_CACHE_TTL='' CLAUDE_CODE_PROMPT_CACHE_TTL='' ENABLE_PROMPT_CACHING_1H='' FORCE_PROMPT_CACHING_5M='' bash "$SL_CMD"
{
  "model": { "display_name": "Claude Sonnet" },
  "prompt_cache": { "warm": true, "ttl": "1h" }
}
JSON
)
if echo "$out" | grep -q 'cache 1h' && ! echo "$out" | grep -q 'cache cold'; then
  pass "statusline-command: ttl duration when expires_at is absent"
else
  fail "statusline-command: duration label missing (got: $out)"
fi

# Test 17e: floor windows use a guaranteed-remaining mark and "?" after the floor.
FLOOR=$((NOW_EPOCH + 720))
out=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH bash "$SL_CMD"
{ "prompt_cache": { "floor": true, "expires_at": $FLOOR } }
JSON
)
out_gone=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH bash "$SL_CMD"
{ "prompt_cache": { "floor": true, "expires_at": 1 } }
JSON
)
if echo "$out" | grep -q 'cache ≥12m00' && echo "$out_gone" | grep -q 'cache ?'; then
  pass "statusline-command: floor countdown and elapsed marker"
else
  fail "statusline-command: floor label failed (got: $out | $out_gone)"
fi

# Test 17f: the extension draws its own countdown; the script stays quiet.
out=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH AI_STATUSLINE_CACHE_TTL=1h bash "$SL_CMD"
{ "prompt_cache": { "display": "extension", "ttl": "5m", "expires_at": $EXP } }
JSON
)
if ! echo "$out" | grep -q 'cache '; then
  pass "statusline-command: display=extension suppresses the cache segment"
else
  fail "statusline-command: extension display still printed cache (got: $out)"
fi

# Test 17g: Cursor reads prompt_cache.ttl and expires_at.
out=$(cat << JSON | AI_STATUSLINE_NOW=$NOW_EPOCH AI_STATUSLINE_CACHE_TTL='' bash "$SL_CURSOR"
{
  "model": { "display_name": "Cursor" },
  "workspace": { "current_dir": "/" },
  "prompt_cache": { "ttl": "1h", "expires_at": $EXP, "warm": true }
}
JSON
)
out_ttl=$(cat << 'JSON' | AI_STATUSLINE_CACHE_TTL='' CLAUDE_CODE_PROMPT_CACHE_TTL='' ENABLE_PROMPT_CACHING_1H='' FORCE_PROMPT_CACHING_5M='' bash "$SL_CURSOR"
{
  "model": { "display_name": "Cursor" },
  "workspace": { "current_dir": "/" },
  "prompt_cache": { "ttl": "1h" }
}
JSON
)
if echo "$out" | grep -q 'cache 4m02' && echo "$out_ttl" | grep -q 'cache 1h'; then
  pass "statusline-cursor: prompt_cache countdown and ttl"
else
  fail "statusline-cursor: prompt_cache mapping failed (got: $out | $out_ttl)"
fi

# --- Segmento de cota (ai-usage) ---
# Script copiado para ~/.claude/ de mentira: o harness sai do diretório de instalação.
CLAUDE_HOME="$USAGE_T/home/.claude"
mkdir -p "$CLAUDE_HOME" && cp "$SL_CMD" "$CLAUDE_HOME/statusline-command.sh"
RL_PAYLOAD=$(cat << JSON
{
  "model": { "display_name": "Claude Sonnet" },
  "workspace": { "current_dir": "/" },
  "rate_limits": {
    "five_hour": { "used_percentage": 23, "resets_at": $((NOW_EPOCH + 7980)) },
    "seven_day": { "used_percentage": 41, "resets_at": $((NOW_EPOCH + 300000)) }
  }
}
JSON
)
PLAIN_PAYLOAD='{"model":{"display_name":"Claude Sonnet"},"workspace":{"current_dir":"/"}}'

# Test 18: native Claude rate_limits render as the last group, on one line
out=$(printf '%s' "$RL_PAYLOAD" | bash "$CLAUDE_HOME/statusline-command.sh")
if echo "$out" | grep -q "5h 23%" && echo "$out" | grep -q "sem 41%" && [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ]; then
  pass "statusline-command: Claude rate_limits -> usage segment (5h 23%, sem 41%, 1 line)"
else
  fail "statusline-command: Claude rate_limits usage segment missing (got: $out)"
fi

# Test 19: AI_STATUSLINE_USAGE_PROVIDER=off hides the segment, native rate_limits included
out=$(printf '%s' "$RL_PAYLOAD" | AI_STATUSLINE_USAGE_PROVIDER=off bash "$CLAUDE_HOME/statusline-command.sh")
if echo "$out" | grep -q "Sonnet" && ! echo "$out" | grep -q "5h 23%" && ! echo "$out" | grep -q "⏳"; then
  pass "statusline-command: AI_STATUSLINE_USAGE_PROVIDER=off hides native usage"
else
  fail "statusline-command: off did not hide usage (got: $out)"
fi

# Test 20: no usage data and empty cache -> no usage text, no dangling separator
out=$(printf '%s' "$PLAIN_PAYLOAD" | bash "$CLAUDE_HOME/statusline-command.sh")
if echo "$out" | grep -q "Sonnet" && ! echo "$out" | grep -qE "⏳|💰" \
   && ! printf '%s' "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -qE '\|[[:space:]]*$'; then
  pass "statusline-command: no usage data -> no segment, no dangling |"
else
  fail "statusline-command: empty usage left residue (got: $out)"
fi

# Test 21: pre-seeded cache for the dummy provider shows in both renderers
mkdir -p "$USAGE_T/cache"
printf '{"v":1,"provider":"dummy","source":"active","fetched_at":%s,"ok":true,"error":null,"plan":null,"windows":[{"label":"5h","remaining_pct":77,"resets_at":%s}],"balance":null}' \
  "$NOW_EPOCH" "$((NOW_EPOCH + 7980))" >"$USAGE_T/cache/dummy.json"
out_sl=$(printf '%s' "$PLAIN_PAYLOAD" | AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_PROVIDERS_DIR="$DIR/usage/fixtures/providers" bash "$SL_CMD")
out_cu=$(cat << 'JSON' | AI_STATUSLINE_USAGE_PROVIDER=dummy AI_USAGE_PROVIDERS_DIR="$DIR/usage/fixtures/providers" bash "$SL_CURSOR"
{ "model": { "display_name": "Claude Sonnet" }, "workspace": { "current_dir": "/" },
  "context_window": { "context_window_size": 200000, "used_percentage": 10 } }
JSON
)
if echo "$out_sl" | grep -q "5h 23%" && echo "$out_cu" | grep -q "5h 23%"; then
  pass "statusline-command + statusline-cursor: cached dummy provider segment shown"
else
  fail "dummy cache segment missing (sl: $out_sl | cursor: $out_cu)"
fi

# Test 22: AI_STANDARDS_HOME without ai-usage -> segment skipped, renderers print normally
out=$(printf '%s' "$RL_PAYLOAD" | AI_STANDARDS_HOME=/nonexistent bash "$CLAUDE_HOME/statusline-command.sh" 2>&1); rc=$?
out_cu=$(cat << 'JSON' | AI_STANDARDS_HOME=/nonexistent bash "$SL_CURSOR" 2>&1
{ "model": { "display_name": "Claude Sonnet" }, "workspace": { "current_dir": "/" },
  "context_window": { "context_window_size": 200000, "used_percentage": 10 } }
JSON
)
if [ "$rc" = 0 ] && echo "$out" | grep -q "Sonnet" && ! echo "$out" | grep -q "5h 23%" \
   && echo "$out_cu" | grep -q "10%"; then
  pass "renderers print normally when ai-usage is missing"
else
  fail "missing ai-usage broke a renderer (rc=$rc got: $out | cursor: $out_cu)"
fi

# Test 23: harness passed to ai-usage. A stub ai-usage echoes AI_USAGE_HARNESS.
STUB_HOME="$USAGE_T/stub-home"; mkdir -p "$STUB_HOME/statusline/usage"
cat > "$STUB_HOME/statusline/usage/ai-usage" << 'STUB'
#!/usr/bin/env bash
cat >/dev/null
printf '[usage:%s]' "$AI_USAGE_HARNESS"
STUB
chmod +x "$STUB_HOME/statusline/usage/ai-usage"
seen_harness() { # script payload [VAR=val...] -> saída do renderer
  local script=$1 payload=$2; shift 2
  printf '%s' "$payload" | env -u CLAUDE_CONFIG_DIR AI_STANDARDS_HOME="$STUB_HOME" "$@" bash "$script" 2>/dev/null
}
mism=""
for pair in claude:.claude antigravity:.gemini/antigravity-cli copilot:.copilot grok:.grok \
            kimi:.kimi-code pi:.pi/agent qwen:.qwen; do
  want=${pair%%:*}; rel=${pair#*:}
  mkdir -p "$USAGE_T/inst/$rel" && cp "$SL_CMD" "$USAGE_T/inst/$rel/statusline-command.sh"
  seen_harness "$USAGE_T/inst/$rel/statusline-command.sh" "$PLAIN_PAYLOAD" | grep -qF "[usage:$want]" \
    || mism="$mism $rel->$want"
done
mkdir -p "$USAGE_T/cfg" && cp "$SL_CMD" "$USAGE_T/cfg/statusline-command.sh"
seen_harness "$USAGE_T/cfg/statusline-command.sh" "$PLAIN_PAYLOAD" CLAUDE_CONFIG_DIR="$USAGE_T/cfg" \
  | grep -qF "[usage:claude]" || mism="$mism CLAUDE_CONFIG_DIR->claude"
seen_harness "$USAGE_T/inst/.claude/statusline-command.sh" '{"harness":"Kimi","model":{"id":"x"}}' \
  | grep -qF "[usage:kimi]" || mism="$mism payload.harness"
seen_harness "$SL_CMD" "$PLAIN_PAYLOAD" | grep -qF "[usage:]" || mism="$mism repo->empty"
printf '%s' "$PLAIN_PAYLOAD" | env -u CLAUDE_CONFIG_DIR AI_STANDARDS_HOME="$STUB_HOME" bash "$SL_CURSOR" 2>/dev/null \
  | grep -qF "[usage:cursor]" || mism="$mism cursor"
if [ -z "$mism" ]; then
  pass "harness detection: payload > install dir > CLAUDE_CONFIG_DIR; cursor fixed"
else
  fail "harness detection mismatch:$mism"
fi
if seen_harness "$CLAUDE_HOME/statusline-command.sh" "$PLAIN_PAYLOAD" AI_STATUSLINE_USAGE_PROVIDER=off \
   | grep -qF "[usage:"; then
  fail "off still calls ai-usage"
else
  pass "off skips the ai-usage call (renderer does not spawn it)"
fi

# Test: opt-in payload dump (diagnóstico), 0600, nos dois renderers
dump_ok=1
for r in "$SL_CMD" "$SL_CURSOR"; do
  dump="$(mktemp -u "${TMPDIR:-/tmp}/sl-dump.XXXXXX")"
  printf '%s' '{"model":{"display_name":"dump"},"cwd":"/tmp"}' | AI_STATUSLINE_DEBUG_PAYLOAD="$dump" bash "$r" >/dev/null 2>&1
  { [ -f "$dump" ] && grep -q '"dump"' "$dump" && [ -z "$(find "$dump" -perm -044 2>/dev/null)" ]; } || dump_ok=0
  rm -f "$dump"
done
if [ "$dump_ok" -eq 1 ]; then
  pass "AI_STATUSLINE_DEBUG_PAYLOAD dumps the payload privately (both renderers)"
else
  fail "AI_STATUSLINE_DEBUG_PAYLOAD dump missing or not private"
fi

# Test: layout por largura (AI_STATUSLINE_COLUMNS / terminal_width / COLUMNS)
LAY_T="$USAGE_T/lay/very-long-project-directory-name"
mkdir -p "$LAY_T"
git -C "$LAY_T" init -q 2>/dev/null
git -C "$LAY_T" checkout -q -b feature/a-really-long-branch-name-for-layout 2>/dev/null
lay_payload=$(printf '{"model":{"display_name":"Claude Opus 5.5"},"workspace":{"current_dir":"%s"},"context_window":{"context_window_size":200000,"used_percentage":28.5},"cost":{"total_cost_usd":1.82}}' "$LAY_T")
lay_lines() { printf '%s\n' "$1" | awk 'END{print NR}'; }
lay_max() { printf '%s\n' "$1" | awk '{ if (length($0) > m) m = length($0) } END{print m+0}'; }

out=$(printf '%s' "$lay_payload" | AI_STATUSLINE_COLUMNS=400 AI_STATUSLINE_MAX_LINES=2 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
if [ "$(lay_lines "$out")" -eq 1 ] && echo "$out" | grep -q "very-long-project-directory-name feature/a-really-long" && echo "$out" | grep -q "57k/200k"; then
  pass "layout: wide terminal keeps one full line"
else
  fail "layout: wide terminal should be one full line (got: $out)"
fi

out=$(printf '%s' "$lay_payload" | AI_STATUSLINE_COLUMNS=130 AI_STATUSLINE_MAX_LINES=2 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
l1=$(printf '%s\n' "$out" | sed -n 1p); l2=$(printf '%s\n' "$out" | sed -n 2p)
if [ "$(lay_lines "$out")" -eq 2 ] && echo "$l1" | grep -q "feature/a-really-long.*Opus 5.5" && echo "$l2" | grep -q "29% (57k/200k, 143k left)" && ! echo "$l2" | grep -q "Opus"; then
  pass "layout: too wide → where (dir, branch, model) on line 1, metrics on line 2"
else
  fail "layout: expected two lines where/metrics (got: $out)"
fi

out=$(printf '%s' "$lay_payload" | AI_STATUSLINE_COLUMNS=88 AI_STATUSLINE_MAX_LINES=2 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
l1=$(printf '%s\n' "$out" | sed -n 1p); l2=$(printf '%s\n' "$out" | sed -n 2p)
if echo "$l1" | grep -q "^ …/lay/very-long-project-directory-name feature/a-really-long-branch-name-for-layout$" && echo "$l2" | grep -q "Opus 5.5.*29%" && ! echo "$out" | grep -q "57k/200k"; then
  pass "layout: long path+branch alone on line 1 (…/parent/dir), model joins metrics, token details dropped"
else
  fail "layout: expected path-only first line (got: $out)"
fi

out=$(printf '%s' "$lay_payload" | AI_STATUSLINE_COLUMNS=150 AI_STATUSLINE_MAX_LINES=1 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
if [ "$(lay_lines "$out")" -eq 1 ] && echo "$out" | grep -q "^ …/lay/very-long" && ! echo "$out" | grep -q "57k/200k" && [ "$(lay_max "$out")" -le 150 ]; then
  pass "layout: single-line harness compacts instead of wrapping"
else
  fail "layout: single-line harness should compact (got: $out)"
fi

out=$(printf '%s' "$lay_payload" | env -u AI_STATUSLINE_COLUMNS COLUMNS=130 AI_STATUSLINE_MAX_LINES=2 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
tw_payload=$(printf '%s' "$lay_payload" | jq -c '. + {terminal_width: 130}')
out_tw=$(printf '%s' "$tw_payload" | env -u AI_STATUSLINE_COLUMNS COLUMNS=999 AI_STATUSLINE_MAX_LINES=2 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" | sed 's/\x1b\[[0-9;]*m//g')
if [ "$(lay_lines "$out")" -eq 2 ] && [ "$(lay_lines "$out_tw")" -eq 2 ]; then
  pass "layout: width from COLUMNS (Claude) and payload terminal_width (Antigravity, wins over COLUMNS)"
else
  fail "layout: COLUMNS / terminal_width not honoured (got: $out / $out_tw)"
fi

kimi=$(printf '%s' "$lay_payload" | jq -c '. + {harness: "kimi"}')
out=$(printf '%s' "$kimi" | env -u AI_STATUSLINE_MAX_LINES AI_STATUSLINE_COLUMNS=130 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD")
claude=$(printf '%s' "$lay_payload" | jq -c '. + {harness: "claude"}')
out_c=$(printf '%s' "$claude" | env -u AI_STATUSLINE_MAX_LINES AI_STATUSLINE_COLUMNS=130 AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD")
if [ "$(lay_lines "$out")" -eq 1 ] && [ "$(lay_lines "$out_c")" -eq 2 ]; then
  pass "layout: two lines only for multi-line harnesses (claude yes, kimi no)"
else
  fail "layout: harness line policy wrong (kimi: $(lay_lines "$out"), claude: $(lay_lines "$out_c"))"
fi

# Test: cwd Windows (Git Bash) — o Claude Code no Windows manda C:\Users\...; sem
# normalizar, printf '%b' come \a (BEL) e falha em \U, e o "~" nunca casa com
# $HOME (/c/Users/...). cygpath falso para rodar igual no Linux/macOS da CI.
WIN_T=$(mktemp -d "$(d=${TMPDIR:-/tmp}; echo "${d%/}")/sl-win.XXXXXX")
cat > "$WIN_T/cygpath" << 'SH'
#!/usr/bin/env bash
p="$2"; d=$(printf '%s' "${p:0:1}" | tr 'A-Z' 'a-z'); r="${p:2}"
printf '/%s%s\n' "$d" "${r//\\//}"
SH
chmod +x "$WIN_T/cygpath"
win_payload='{"model":{"display_name":"Opus"},"workspace":{"current_dir":"C:\\Users\\tester\\ai-standards"},"cwd":"C:\\Users\\tester\\ai-standards"}'
win_err="$WIN_T/err"
out=$(printf '%s' "$win_payload" | PATH="$WIN_T:$PATH" HOME=/c/Users/tester AI_STATUSLINE_USAGE_PROVIDER=off bash "$SL_CMD" 2> "$win_err")
plain=$(printf '%s' "$out" | sed $'s/\x1b\\[[0-9;]*m//g')
if printf '%s' "$plain" | grep -q '~/ai-standards' && ! printf '%s' "$plain" | grep -q $'[\\\a]' && [ ! -s "$win_err" ]; then
  pass "statusline-command: Windows cwd normalizado via cygpath (~/ai-standards, sem escapes)"
else
  fail "statusline-command: Windows cwd quebrado (got: $plain; stderr: $(cat "$win_err"))"
fi
rm -rf "$WIN_T"

# Test: pi-extensions/statusline/cache-policy.ts é cópia exata de statusline/cache-policy.ts
# (o loader do pi resolve imports pelo caminho do symlink de deploy, então a
# extensão não pode importar ../.. fora do próprio diretório; e o guard de
# test-skill-symlinks.sh proíbe symlinks dentro de pi-extensions/. Por isso a
# cópia local — e este cmp impede que ela drifte da fonte).
if cmp -s "$ROOT/statusline/cache-policy.ts" \
        "$ROOT/pi-extensions/statusline/cache-policy.ts"; then
  pass "pi-extension cache-policy.ts é cópia idêntica à fonte em statusline/"
else
  fail "pi-extensions/statusline/cache-policy.ts divergiu de statusline/cache-policy.ts — copie de novo"
fi

# Test: alias zai-signed → zai. Os modelos "GLM (signed)" do opencode (provider
# custom zai-signed) consomem a mesma cota do Z.AI Coding Plan; sem o alias,
# provider explícito desconhecido para sem inventar outro e o footer fica sem
# segmento de uso nesses modelos.
zid=$(printf '%s' '{"model":{"provider":"zai-signed","base_url":"https://api.z.ai/api/paas/v4"},"auth":"api_key"}' \
  | bash "$ROOT/statusline/usage/ai-usage" resolve --harness opencode)
if [ "$zid" = "zai" ]; then
  pass "ai-usage resolve: alias zai-signed → zai"
else
  fail "ai-usage resolve: zai-signed não resolveu para zai (got: '$zid')"
fi

exit $FAILED
