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

# Test 17: Claude's documented prompt_cache.ttl payload is shown without relying
# on shell environment overrides.
out=$(cat << 'JSON' | AI_STATUSLINE_CACHE_TTL='' CLAUDE_CODE_PROMPT_CACHE_TTL='' ENABLE_PROMPT_CACHING_1H='' FORCE_PROMPT_CACHING_5M='' bash "$SL_CMD"
{
  "model": { "display_name": "Claude Sonnet" },
  "prompt_cache": { "warm": true, "ttl": "1h", "expires_at": 1738429200 }
}
JSON
)
if echo "$out" | grep -q 'cache 1h'; then
  pass "statusline-command: Claude prompt_cache.ttl from documented payload"
else
  fail "statusline-command: Claude prompt_cache.ttl was ignored (got: $out)"
fi

exit $FAILED
