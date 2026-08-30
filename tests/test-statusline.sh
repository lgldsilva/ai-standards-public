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
  "vim": {
    "mode": "NORMAL"
  },
  "worktree": {
    "name": "refactor-status"
  }
}
JSON
)
if echo "$out" | grep -q "(Thinking)" && echo "$out" | grep -q "25%" && echo "$out" | grep -q "51k/200k, 149k left" && echo "$out" | grep -q '\$0.42'; then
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
tmpdir=$(mktemp -d)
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

exit $FAILED
