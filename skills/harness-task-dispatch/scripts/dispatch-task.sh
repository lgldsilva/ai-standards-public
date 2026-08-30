#!/usr/bin/env bash
# dispatch-task.sh — launch one explicit harness task in a safe tmux window.
#
# This script runs on the target host. The skill documents the SSH wrapper for
# remote use; keeping the actual launcher target-side avoids copying ad-hoc
# shell code and makes the same behavior available on macOS and Linux.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  dispatch-task.sh --harness NAME --model MODEL --project DIR
                   (--task TEXT | --task-file FILE | --task-stdin)
                   [--host local] [--session NAME] [--window NAME]
                   [--attach | --switch-client [--client-tty TTY]]
                   [--no-tmux] [--dry-run]

Supported harnesses: claude, codex, opencode, pi, gemini
EOF
}

die() {
  printf 'dispatch-task: %s\n' "$*" >&2
  exit 2
}

need_arg() {
  [ "$#" -ge 2 ] || die "missing value for $1"
}

valid_ssh_target() {
  case "$1" in
    ''|-*|*[!A-Za-z0-9_.:@\[\]-]*) return 1 ;;
    *) return 0 ;;
  esac
}

valid_name() {
  case "$1" in
    ''|*[!A-Za-z0-9_.-]*) return 1 ;;
    *) return 0 ;;
  esac
}

shell_quote() {
  # Bash, zsh, and the standard remote login shells used here understand the
  # %q form. This is only used for tmux command strings; direct execution
  # below always uses an argv array.
  printf '%q' "$1"
}

command_string() {
  local arg result=''
  for arg in "$@"; do
    if [ -n "$result" ]; then
      result="$result "
    fi
    result="$result$(shell_quote "$arg")"
  done
  printf '%s' "$result"
}

HOST=local
HARNESS=
MODEL=
PROJECT=
SESSION=
WINDOW=
TASK=
TASK_FILE=
TASK_MODE=
ATTACH=0
SWITCH_CLIENT=0
CLIENT_TTY=
NO_TMUX=0
DRY_RUN=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --host)
      need_arg "$@"; HOST=$2; shift 2 ;;
    --harness)
      need_arg "$@"; HARNESS=$2; shift 2 ;;
    --model)
      need_arg "$@"; MODEL=$2; shift 2 ;;
    --project)
      need_arg "$@"; PROJECT=$2; shift 2 ;;
    --task)
      [ -z "$TASK_MODE" ] || die 'choose only one of --task, --task-file, --task-stdin'
      need_arg "$@"; TASK=$2; TASK_MODE=text; shift 2 ;;
    --task-file)
      [ -z "$TASK_MODE" ] || die 'choose only one of --task, --task-file, --task-stdin'
      need_arg "$@"
      TASK_FILE="$2"
      TASK_MODE="file"
      shift 2 ;;
    --task-stdin)
      [ -z "$TASK_MODE" ] || die 'choose only one of --task, --task-file, --task-stdin'
      TASK_MODE=stdin; shift ;;
    --session)
      need_arg "$@"; SESSION=$2; shift 2 ;;
    --window)
      need_arg "$@"; WINDOW=$2; shift 2 ;;
    --attach)
      ATTACH=1; shift ;;
    --switch-client)
      SWITCH_CLIENT=1; shift ;;
    --client-tty)
      need_arg "$@"; CLIENT_TTY=$2; shift 2 ;;
    --no-tmux)
      NO_TMUX=1; shift ;;
    --dry-run)
      DRY_RUN=1; shift ;;
    --help|-h)
      usage; exit 0 ;;
    *)
      die "unknown option: $1" ;;
  esac
done

[ -n "$HARNESS" ] || die '--harness is required'
[ -n "$MODEL" ] || die '--model is required'
[ -n "$PROJECT" ] || die '--project is required'
[ -n "$TASK_MODE" ] || die 'one task source is required'

case "$HARNESS" in
  claude|codex|opencode|pi|gemini) ;;
  *) die "unsupported harness '$HARNESS'; use one of claude, codex, opencode, pi, gemini" ;;
esac

case "$MODEL" in
  *$'\r'*|*$'\n'*) die '--model cannot contain a newline' ;;
esac

if [ "$TASK_MODE" = file ]; then
  [ -f "$TASK_FILE" ] || die "task file does not exist: $TASK_FILE"
  [ -r "$TASK_FILE" ] || die "task file is not readable: $TASK_FILE"
  TASK=$(<"$TASK_FILE")
elif [ "$TASK_MODE" = stdin ]; then
  TASK=$(/bin/cat)
fi
[ -n "$TASK" ] || die 'task is empty'

if [ "$ATTACH" -eq 1 ] && [ "$SWITCH_CLIENT" -eq 1 ]; then
  die 'choose only one of --attach and --switch-client'
fi
if [ -n "$CLIENT_TTY" ] && [ "$SWITCH_CLIENT" -eq 0 ]; then
  die '--client-tty requires --switch-client'
fi
case "$CLIENT_TTY" in
  *$'\r'*|*$'\n'*) die '--client-tty cannot contain a newline' ;;
esac
if [ "$NO_TMUX" -eq 1 ] && [ "$SWITCH_CLIENT" -eq 1 ]; then
  die '--switch-client requires tmux'
fi

case "$HOST" in
  local|localhost) ;;
  *)
    valid_ssh_target "$HOST" || die "invalid SSH host: $HOST"
    # The remote login shell expands this literal tilde; local expansion would
    # incorrectly point at the caller's home directory.
    # shellcheck disable=SC2088
    REMOTE_SCRIPT='~/.config/ai-standards/skills/harness-task-dispatch/scripts/dispatch-task.sh'
    REMOTE_ARGS=(
      --harness "$HARNESS"
      --model "$MODEL"
      --project "$PROJECT"
      --task-stdin
    )
    [ -n "$SESSION" ] && REMOTE_ARGS+=(--session "$SESSION")
    [ -n "$WINDOW" ] && REMOTE_ARGS+=(--window "$WINDOW")
    [ "$ATTACH" -eq 1 ] && REMOTE_ARGS+=(--attach)
    [ "$SWITCH_CLIENT" -eq 1 ] && REMOTE_ARGS+=(--switch-client)
    [ -n "$CLIENT_TTY" ] && REMOTE_ARGS+=(--client-tty "$CLIENT_TTY")
    [ "$NO_TMUX" -eq 1 ] && REMOTE_ARGS+=(--no-tmux)
    [ "$DRY_RUN" -eq 1 ] && REMOTE_ARGS+=(--dry-run)
    REMOTE_COMMAND="$REMOTE_SCRIPT"
    for remote_arg in "${REMOTE_ARGS[@]}"; do
      REMOTE_COMMAND="$REMOTE_COMMAND $(shell_quote "$remote_arg")"
    done
    printf 'dispatch=remote host=%s harness=%s model=%s project=%s\n' \
      "$HOST" "$HARNESS" "$MODEL" "$PROJECT"
    if [ "$ATTACH" -eq 1 ]; then
      # -tt is required when the task is transported through a pipe: -t alone
      # may decline allocation because the launcher's stdin is not a tty.
      printf '%s' "$TASK" | ssh -tt -- "$HOST" "$REMOTE_COMMAND"
    else
      printf '%s' "$TASK" | ssh -- "$HOST" "$REMOTE_COMMAND"
    fi
    exit $?
    ;;
esac

# These are literal tokens resolved only after the target shell/user is known.
# shellcheck disable=SC2088,SC2016
TILDE='~'
# shellcheck disable=SC2088
TILDE_SLASH='~/'
# shellcheck disable=SC2016
HOME_TOKEN='$HOME'
# shellcheck disable=SC2016
HOME_TOKEN_SLASH='$HOME/'
case "$PROJECT" in
  "$TILDE") PROJECT="$HOME" ;;
  "$TILDE_SLASH"*) PROJECT="$HOME/${PROJECT#"$TILDE_SLASH"}" ;;
  "$HOME_TOKEN") PROJECT="$HOME" ;;
  "$HOME_TOKEN_SLASH"*) PROJECT="$HOME/${PROJECT#"$HOME_TOKEN_SLASH"}" ;;
esac

PROJECT=$(cd -P -- "$PROJECT" 2>/dev/null && pwd -P) \
  || die "project is not an accessible directory: $PROJECT"
[ "$PROJECT" != / ] || die 'refusing filesystem root as project'
[ "$PROJECT" != "$HOME" ] || die 'refusing home directory itself as project'

if ! REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel 2>/dev/null); then
  die "project is not inside a Git repository: $PROJECT"
fi

HARNESS_BIN=$(command -v "$HARNESS" 2>/dev/null) \
  || die "harness is not installed on $(hostname -s 2>/dev/null || hostname): $HARNESS"
if ! HELP_OUTPUT=$("$HARNESS_BIN" --help 2>&1); then
  die "cannot inspect harness help: $HARNESS"
fi
case "$HELP_OUTPUT" in
  *--model*) ;;
  *) die "harness does not advertise --model: $HARNESS" ;;
esac

case "$HARNESS" in
  claude)   CMD=("$HARNESS_BIN" --model "$MODEL" "$TASK") ;;
  codex)    CMD=("$HARNESS_BIN" --model "$MODEL" "$TASK") ;;
  opencode) CMD=("$HARNESS_BIN" --model "$MODEL" --prompt "$TASK") ;;
  pi)       CMD=("$HARNESS_BIN" --model "$MODEL" "$TASK") ;;
  gemini)   CMD=("$HARNESS_BIN" --model "$MODEL" "$TASK") ;;
esac

if [ "$NO_TMUX" -eq 0 ]; then
  if [ -z "$SESSION" ]; then
    if [ -n "${TMUX:-}" ]; then
      SESSION=$(tmux display-message -p '#S')
    else
      SESSION=task-dispatch
    fi
  fi
  valid_name "$SESSION" || die "invalid tmux session name: $SESSION"
  if [ -z "$WINDOW" ]; then
    WINDOW="task-$(date +%Y%m%d-%H%M%S)-$$"
  fi
  valid_name "$WINDOW" || die "invalid tmux window name: $WINDOW"
fi

if [ "$NO_TMUX" -eq 1 ] && [ "$ATTACH" -eq 1 ]; then
  die '--attach requires tmux'
fi

if [ "$NO_TMUX" -eq 0 ]; then
  TMUX_BIN=$(command -v tmux 2>/dev/null) \
    || die 'tmux is not installed; use --no-tmux only with an interactive local terminal'

  if [ "$SWITCH_CLIENT" -eq 1 ]; then
    # Capture clients before creating the task session. This lets a remote
    # launch switch the user's already-open tmux client, while refusing to
    # guess when several terminals are attached.
    PREEXISTING_CLIENTS=()
    mapfile -t PREEXISTING_CLIENTS < <("$TMUX_BIN" list-clients -F '#{client_tty}' 2>/dev/null || true)
    if [ -n "$CLIENT_TTY" ]; then
      CLIENT_FOUND=0
      for EXISTING_CLIENT in "${PREEXISTING_CLIENTS[@]}"; do
        if [ "$EXISTING_CLIENT" = "$CLIENT_TTY" ]; then
          CLIENT_FOUND=1
          break
        fi
      done
      [ "$CLIENT_FOUND" -eq 1 ] \
        || die "tmux client is not attached: $CLIENT_TTY"
    else
      case "${#PREEXISTING_CLIENTS[@]}" in
        1) CLIENT_TTY=${PREEXISTING_CLIENTS[0]} ;;
        0) die 'no existing tmux client; use --attach or attach manually' ;;
        *) die "multiple tmux clients are attached; use --client-tty explicitly" ;;
      esac
    fi
  fi
fi

printf 'target host=%s user=%s\n' "$(hostname -s 2>/dev/null || hostname)" "$(id -un)"
printf 'project=%s repo=%s\n' "$PROJECT" "$REPO_ROOT"
printf 'harness=%s model=%s\n' "$HARNESS" "$MODEL"
printf 'tmux=%s session=%s window=%s attach=%s switch_client=%s client_tty=%s\n' \
  "$([ "$NO_TMUX" -eq 1 ] && printf disabled || printf enabled)" \
  "${SESSION:--}" "${WINDOW:--}" "$ATTACH" "$SWITCH_CLIENT" "${CLIENT_TTY:--}"

if [ "$DRY_RUN" -eq 1 ]; then
  DISPLAY_CMD=("${CMD[@]}")
  DISPLAY_CMD[${#DISPLAY_CMD[@]} - 1]='<task>'
  printf 'status=dry-run\n'
  printf 'command=%s\n' "$(command_string "${DISPLAY_CMD[@]}")"
  exit 0
fi

if [ "$NO_TMUX" -eq 1 ]; then
  cd -- "$PROJECT"
  exec "${CMD[@]}"
fi

if "$TMUX_BIN" has-session -t "$SESSION" 2>/dev/null; then
  if "$TMUX_BIN" list-windows -t "$SESSION" -F '#{window_name}' 2>/dev/null \
      | grep -Fqx -- "$WINDOW"; then
    die "tmux window already exists: $SESSION:$WINDOW"
  fi
  "$TMUX_BIN" new-window -d -t "$SESSION:" -n "$WINDOW" -c "$PROJECT" \
    "$(command_string "${CMD[@]}")"
  SESSION_STATE=existing
else
  "$TMUX_BIN" new-session -d -s "$SESSION" -n "$WINDOW" -c "$PROJECT" \
    "$(command_string "${CMD[@]}")"
  SESSION_STATE=new
fi

printf 'status=started host=%s session=%s:%s session_state=%s\n' \
  "$(hostname -s 2>/dev/null || hostname)" "$SESSION" "$WINDOW" "$SESSION_STATE"

if [ "$SWITCH_CLIENT" -eq 1 ]; then
  "$TMUX_BIN" switch-client -c "$CLIENT_TTY" -t "$SESSION:$WINDOW"
  printf 'status=switched-client client_tty=%s target=%s:%s\n' \
    "$CLIENT_TTY" "$SESSION" "$WINDOW"
elif [ "$ATTACH" -eq 1 ]; then
  if [ -n "${TMUX:-}" ]; then
    exec "$TMUX_BIN" switch-client -t "$SESSION:$WINDOW"
  fi
  if [ -e /dev/tty ]; then
    exec </dev/tty
  fi
  exec "$TMUX_BIN" attach-session -t "$SESSION:$WINDOW"
fi
