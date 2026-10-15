#!/usr/bin/env bash
# test-dispatch-task.sh — regression tests for dispatch-task.sh mux handling.
# Covers:
#  (1) --mux validation (tmux default, herdr opt-in, invalid rejected)
#  (2) tmux path unchanged (legacy dry-run + fake-tmux execution)
#  (3) herdr dry-run plan output
#  (4) herdr execution: starts named session, creates workspace, waits for
#      pane readiness (dropped pre-rc input is retried), runs harness command
#  (5) herdr refuses --switch-client and existing workspace labels
set -uo pipefail
AIS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$AIS/skills/harness-task-dispatch/scripts/dispatch-task.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/repo"
REPO="$(cd -P "$T/repo" && pwd -P)"
cd "$REPO" || exit 1
git init -q -b main
git config core.hooksPath "$T/no-hooks"; mkdir -p "$T/no-hooks"
git config commit.gpgsign false
git config user.name t; git config user.email t@t
echo x > x; git add x; git commit -q --no-gpg-sign -m "chore: init"

pass=0; fail=0
check() { # description expected_exit actual_exit
  if [ "$2" -eq "$3" ]; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (expected exit $2, got $3)"; fail=$((fail+1)); fi
}
has() { # description file substring
  if grep -qF -- "$3" "$2" 2>/dev/null; then echo "  ✓ $1"; pass=$((pass+1))
  else echo "  ✗ $1 (missing in $2: $3)"; fail=$((fail+1)); fi
}

# ── fakes ────────────────────────────────────────────────────────────────────
cat > "$T/bin/pi" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --help) printf 'usage: pi [--model M] [PROMPT]\n  --model\n';;
  *) printf 'pi ran: %s\n' "$*";;
esac
EOF

cat > "$T/bin/tmux" <<'EOF'
#!/usr/bin/env bash
echo "tmux $*" >> "$FAKE_LOG/tmux.log"
case "$1" in
  has-session) exit "${FAKE_TMUX_HAS:-1}" ;;
  *) exit 0 ;;
esac
EOF

# fake herdr with state file: session status, workspaces, pane-run loss counter
cat > "$T/bin/herdr" <<'EOF'
#!/usr/bin/env bash
state="$FAKE_LOG/herdr-state"
count="$FAKE_LOG/herdr-pane-run-count"
touch "$state"

sess=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --session) sess="$2"; shift 2 ;;
    *) break ;;
  esac
done

cmd="$1"
subcmd="${2:-}"

case "$cmd $subcmd" in
  "server "*)
    {
      grep -v "^session=$sess|" "$state" 2>/dev/null || true
      echo "session=$sess|running"
    } > "$state.tmp" && mv "$state.tmp" "$state"
    echo "fake herdr server started for $sess" >> "$FAKE_LOG/herdr.log"
    exit 0
    ;;
  "session list")
    echo "name                 status   directory              socket"
    sed -n 's/^session=\([^|]*\)|\(.*\)/\1                  \2     \/tmp/p' "$state"
    exit 0
    ;;
  "workspace list")
    sed -n 's/^workspace=\(.*\)/\1/p' "$state" | python3 -c '
import json, sys
labels = [l.strip() for l in sys.stdin if l.strip()]
print(json.dumps({"result": {"workspaces": [{"label": l, "workspace_id": "w%d" % (i + 1)} for i, l in enumerate(labels)]}}))'
    exit 0
    ;;
  "workspace create")
    label=""; cwd=""
    prev=""
    for a in "$@"; do
      case "$prev" in
        --label) label="$a" ;;
        --cwd) cwd="$a" ;;
      esac
      prev="$a"
    done
    echo "workspace=$label" >> "$state"
    echo "workspace create $label cwd=$cwd" >> "$FAKE_LOG/herdr.log"
    printf '{"result":{"workspace":"w9","tab":"w9:t1","root_pane":{"pane_id":"w9:p1"}}}\n'
    exit 0
    ;;
  "pane run")
    n=$(( $(cat "$count" 2>/dev/null || echo 0) + 1 ))
    echo "$n" > "$count"
    echo "pane run call $n: $4" >> "$FAKE_LOG/herdr.log"
    # simulate the real herdr dropping input while the pane shell runs its rc:
    # the first two pane run calls are lost
    [ "$n" -le 2 ] && exit 0
    # marker probe: extract '> path' and touch it so the dispatcher sees readiness
    case "$4" in
      *"printf ok > "*)
        path="$(printf '%s' "$4" | sed "s/.*> '\([^']*\)'.*/\1/")"
        [ -n "$path" ] && touch "$path"
        ;;
    esac
    exit 0
    ;;
  "--version "*) echo "herdr 0.8.2-fake" ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$T/bin/pi" "$T/bin/tmux" "$T/bin/herdr"

mkdir -p "$T/log"
export FAKE_LOG="$T/log"
export PATH="$T/bin:$PATH"
unset TMUX HERDR_PANE_ID 2>/dev/null || true

TASK_FILE="$T/task.md"
printf 'do the thing\n' > "$TASK_FILE"

# ── (1) --mux validation ─────────────────────────────────────────────────────
"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux bogus --dry-run > "$T/log/o1" 2>&1
check "invalid --mux rejected" 2 $?
has "invalid --mux message" "$T/log/o1" "unsupported mux 'bogus'"

"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --switch-client --dry-run > "$T/log/o2" 2>&1
check "herdr --switch-client rejected" 2 $?
has "herdr switch-client message" "$T/log/o2" "no --switch-client equivalent"

mkdir -p "$T/noherdr"
ln -s "$T/bin/pi" "$T/noherdr/pi"
PATH="$T/noherdr:/usr/bin:/bin" "$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --dry-run > "$T/log/o3" 2>&1
check "herdr missing binary rejected" 2 $?
has "herdr missing message" "$T/log/o3" "herdr is not installed"

# ── (2) tmux legacy path unchanged ───────────────────────────────────────────
"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --session s1 --window w1 --dry-run > "$T/log/o4" 2>&1
check "tmux default dry-run rc" 0 $?
has "tmux dry-run status" "$T/log/o4" "status=dry-run"
has "tmux dry-run command line" "$T/log/o4" "pi --model m1"

FAKE_TMUX_HAS=1 "$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --session s1 --window w1 > "$T/log/o5" 2>&1
check "tmux fake execution rc" 0 $?
has "tmux started new session" "$T/log/o5" "session_state=new"
has "tmux new-session invoked" "$T/log/tmux.log" "new-session -d -s s1 -n w1"

# ── (3) herdr dry-run plan ───────────────────────────────────────────────────
"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --session hs1 --window hw1 --dry-run > "$T/log/o6" 2>&1
check "herdr dry-run rc" 0 $?
has "herdr plan workspace" "$T/log/o6" "plan=herdr --session hs1 workspace create --label hw1 --cwd $REPO"
has "herdr plan pane run" "$T/log/o6" "plan=herdr pane run <root-pane>"

# ── (4) herdr execution against fake socket API ──────────────────────────────
"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --session hs1 --window hw1 > "$T/log/o7" 2>&1
check "herdr execution rc" 0 $?
has "herdr session started" "$T/log/o7" "session_state=new"
has "herdr started line" "$T/log/o7" "status=started host="
has "herdr started mux tag" "$T/log/o7" "mux=herdr"
has "herdr workspace created" "$T/log/herdr.log" "workspace create hw1 cwd=$REPO"
has "herdr pane eventually ran harness" "$T/log/herdr.log" "pi --model m1"

# second dispatch into the SAME session: existing session_state, workspace label conflict
"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --session hs1 --window hw1 > "$T/log/o8" 2>&1
check "herdr duplicate workspace rejected" 2 $?
has "herdr duplicate message" "$T/log/o8" "herdr workspace already exists: hs1:hw1"

"$SCRIPT" --harness pi --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --mux herdr --session hs1 --window hw2 > "$T/log/o9" 2>&1
check "herdr second window rc" 0 $?
has "herdr existing session" "$T/log/o9" "session_state=existing"
has "herdr second workspace created" "$T/log/herdr.log" "workspace create hw2 cwd=$REPO"

# ── (5) kimi harness dry-run ─────────────────────────────────────────────────
cat > "$T/bin/kimi" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --help) printf 'usage: kimi [-m MODEL] [-p PROMPT]\n  --model\n';;
  *) printf 'kimi ran: %s\n' "$*";;
esac
EOF
chmod +x "$T/bin/kimi"

"$SCRIPT" --harness kimi --model "kimi-code/kimi-for-coding" --project "$REPO" \
  --task-file "$TASK_FILE" --dry-run > "$T/log/o10" 2>&1
check "kimi dry-run rc" 0 $?
has "kimi command line" "$T/log/o10" "kimi -m kimi-code/kimi-for-coding -p"

# ── (6) cursor-agent + opencode channel dry-runs ─────────────────────────────
cat > "$T/bin/cursor-agent" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --help) printf 'Usage: agent [options] [command] [prompt...]\n  --model <model>              Model to use\n';;
  *) printf 'cursor-agent ran: %s\n' "$*";;
esac
EOF
cat > "$T/bin/opencode-v1" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "run --help") printf 'usage: opencode run [--model M] [MESSAGE]\n  --model\n';;
  "--help ") printf 'usage: opencode [--model M] [--prompt P]\n  --model\n';;
  *) printf 'opencode-v1 ran: %s\n' "$*";;
esac
EOF
chmod +x "$T/bin/cursor-agent" "$T/bin/opencode-v1"

"$SCRIPT" --harness cursor-agent --model "gpt-5" --project "$REPO" \
  --task-file "$TASK_FILE" --dry-run > "$T/log/o11" 2>&1
check "cursor-agent dry-run rc" 0 $?
has "cursor-agent command line" "$T/log/o11" "cursor-agent --model gpt-5"

"$SCRIPT" --harness opencode-v1 --model "opencode-go/muse-spark" --project "$REPO" \
  --task-file "$TASK_FILE" --dry-run > "$T/log/o12" 2>&1
check "opencode-v1 dry-run rc" 0 $?
has "opencode-v1 command line" "$T/log/o12" "opencode-v1 run --model opencode-go/muse-spark"

"$SCRIPT" --harness cursor --model m1 --project "$REPO" \
  --task-file "$TASK_FILE" --dry-run > "$T/log/o13" 2>&1
check "bare cursor rejected rc" 2 $?

echo
echo "test-dispatch-task: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
