---
name: harness-task-dispatch
description: Dispatch a coding task to a specified AI harness on a specified local or remote host, with an exact model, project path, and workspace manager (Herdr tab/workspace or tmux session/window). Supports Claude, Codex, OpenCode (v1/v2 channels), Pi, Gemini, Kimi, Cursor Agent, and other verified harnesses.
disable-model-invocation: true
---

# Harness task dispatch

Use this skill to turn a task request into one explicit launch on one target
machine. It coordinates host, project, harness, model, prompt, and terminal manager
(Herdr or tmux). It does not decide the best model or silently substitute a harness.

## Dispatch contract

Resolve these fields before launching:

| Field | Required value |
|---|---|
| `host` | `local` or an exact SSH alias/address, such as `homeserver` / `homeserver` |
| `project` | Exact path on that host; normally a Git repository or worktree |
| `harness` | Verified CLI: `claude`, `codex`, `opencode`, `opencode-v1`, `opencode-v2`, `pi`, `gemini`, `kimi`, `cursor-agent` |
| `model` | Exact model/provider ID requested by the user; never silently fall back |
| `task` | Complete prompt, acceptance criteria, constraints, and non-goals |
| `mux` | `herdr` (tabs/workspaces) or `tmux` (sessions/windows); `attach` is optional |

If a required field is missing, infer it only from unambiguous context. Ask for
the missing value when guessing could open work on the wrong machine, project,
harness, or model.

## Clarification gate

Ask before launching whenever the request leaves open any of these, even if a
default exists:

- **Target kind:** a subagent of this session, or a new instance of the harness
  (new process, new mux pane/window).
- **Mux and location:** herdr or tmux, and on which host. Detect the active
  herdr server first (`herdr session list`); if one is running, prefer herdr and
  say so. Only fall back to tmux when herdr is absent or the user names tmux.
- **Harness and version:** the exact CLI and version the user means (e.g.
  `opencode` v1 vs `opencode2`). Do not assume the newest or the oldest one.

Ask all open questions in one message. Do not start a dispatch while a question
is pending, and do not treat a default as the user's choice.

## Workflow

1. Parse the request into the dispatch contract and display the resolved target
   before execution.
2. Run a read-only preflight on the target: `hostname`, `id -un`, `pwd -P`,
   `command -v` for the harness and the selected mux (`tmux` / `herdr`),
   harness `--help`, project root, Git branch/status summary, and existing
   sessions (`tmux list-sessions` or `herdr session list`). For a remote
   target also inspect `tmux list-clients` when the mux is tmux so an
   already-open user terminal can be identified; use `ssh` with the exact
   host and use `homelab-ops` when available for remote health and SSH
   conventions.
3. Confirm that the requested model is accepted by that harness. Use its
   documented model flag (`--model` or `-m`) and preserve the exact string.
   Do not discover models by making a paid request, and do not replace an
   unavailable model with a default.
4. Show the final launch summary: host/user, project, harness, exact model,
   mux (`tmux` or `herdr`), session/window, whether the session is new or
   existing, and the task file or prompt source. Do not print secrets or the
   complete prompt if it contains credentials.
5. Launch with `scripts/dispatch-task.sh`. It defaults to a new tmux window
   (`--mux tmux`); pass `--mux herdr` to use herdr instead. Supports local or
   remote `--host`, and supports `--dry-run`, `--session NAME`, `--window
   NAME`, `--attach`, and `--switch-client` (tmux only).
6. Verify the result from the target: command exit status, mux
   session/window, pane command, working directory, and a short startup
   capture. Report `started`, `failed`, or `inconclusive`; do not claim task
   completion merely because the harness process started.

## Herdr behavior

Selected explicitly with `--mux herdr`; the default stays tmux.

- Equivalence: tmux session -> named herdr session (`herdr --session NAME`);
  tmux window -> workspace (`--label NAME` in that session).
- If the named session has no running server, the launcher starts one
  headless (`herdr --session NAME server` under `nohup`, so it survives the
  launching SSH session ending) and waits for the socket.
- An existing workspace with the same label is never overwritten: the launch
  fails, exactly like a duplicate tmux window name.
- The harness command is sent with `herdr pane run ROOT_PANE CMD` in the
  workspace root pane, after a readiness probe: herdr silently drops `pane
  run` input sent while the pane shell is still running its rc, so the
  launcher retries a marker command until the pane actually executes, and
  only then sends the real command once. Herdr's automatic agent detection
  still surfaces blocked/working/done state badges for known harnesses.
- `--attach` runs `herdr --session NAME` (restoring `/dev/tty` first, as with
  tmux). There is no `--switch-client` equivalent: herdr 0.8.x renders the
  same session for every client and its socket API does not expose attached
  clients, so the launcher refuses that flag with mux herdr.
- Requires `python3` on the target to parse socket API output.
- Never send the task via `pane send-text`/`send-keys` loops; the task text
  travels as a single quoted command, like the tmux path.
 
 ## tmux behavior

- An existing session is never overwritten. With `--session NAME`, create a
  new uniquely named window inside that session; fail if the requested window
  name already exists.
- `--attach` attaches the terminal that launched the dispatcher. On a remote
  launch this is the dispatcher's SSH terminal; it does not make a different
  tmux terminal already open by the user change what it displays.
- When the user wants the task to appear in an already-open remote tmux
  terminal, use `--switch-client`. The launcher records attached clients before
  creating the task window and switches exactly one unambiguously identified
  client to `session:window`. With multiple clients, stop and require the
  explicit `--client-tty TTY`; never guess which terminal belongs to the user.
- `--switch-client` and `--attach` are mutually exclusive. If there is no
  existing client, use `--attach` or report that the user must attach manually.
- Without `--session`, use the current tmux session only when already inside
  one; outside tmux, create the named session requested by the caller. Do not
  guess among multiple sessions.
- On a remote host, `--attach` uses forced TTY allocation (`ssh -tt`) because
  the task is transported through stdin. The remote launcher reads the task
  before attaching and then restores `/dev/tty` for interactive use.
- Never send keys into an existing pane, kill a session/window, detach another
  client, or reuse a non-empty window unless the user explicitly names that
  operation and its exact target.
- If the requested session or harness is already running the same task, report
  it and ask whether to resume, fork, or create a separate window.

## Harness command mapping

The launcher uses the target's current working directory and these forms:

```text
claude       --model MODEL PROMPT
codex        --model MODEL PROMPT
opencode     --model MODEL --prompt PROMPT
opencode-v1  --model MODEL --prompt PROMPT (parallel v1 install channel)
opencode-v2  --model MODEL --prompt PROMPT (parallel v2 install channel)
pi           --model MODEL PROMPT
gemini       --model MODEL PROMPT
kimi         -m MODEL -p PROMPT
cursor-agent --model MODEL PROMPT
```

Name the `cursor-agent` binary exactly: the bare `cursor` launcher is an IDE
shim, not the agent CLI, and fails preflight. `opencode-v1`/`opencode-v2`
resolve only on hosts with parallel installs; elsewhere preflight reports the
binary missing — that is the signal to use plain `opencode` on that host.

Use a mapping only after the target's `--help` confirms the flags. Harnesses
that do not expose a safe initial-prompt/model interface are report-only until
their invocation is defined. Do not add dangerous permission bypasses,
unrestricted sandbox flags, or credentials to the generated command.

## Project and Git safety

- Resolve the project path on the target with `pwd -P`; reject `/`, the home
  directory itself, arbitrary unresolved variables, and a path that is not a
  directory. The launcher may resolve only literal `~` and `$HOME/...` forms
  to the target user's home.
- Preserve dirty work, `.env` files, local configuration, and existing
  processes. A dirty tree is information to report, not a reason to discard
  changes.
- For implementation work, prefer a dedicated worktree when the request does
  not explicitly authorize the current checkout. Never create a worktree or
  switch branches silently.
- Put the complete task in a protected task file or stdin. Do not interpolate
  user task text into an unquoted shell command, `eval`, or `tmux send-keys`.
  The launcher keeps prompt text out of its status output.

## Remote execution boundaries

- Use only the named SSH host and current user unless the user explicitly
  authorizes another account. Preflight host identity, project path, disk
  state, and running sessions before launching.
- The skill may start the requested harness and tmux window. It may not install
  software, change shell startup files, copy credentials, deploy services,
  mutate production data, or alter another user's sessions as a side effect.
- If the skill is missing on the target, stop and synchronize `ai-standards`; do
  not paste an unreviewed ad-hoc launcher over SSH.
- For a remote task, the source skill path is normally
  `~/.config/ai-standards/skills/harness-task-dispatch/` after GitOps sync.

## Examples

Local task in the already open session `0`, creating a new window and
attaching to it:

```bash
scripts/dispatch-task.sh \
  --host local \
  --harness codex \
  --model '<exact-model-id>' \
  --project "$HOME/Projetos/updash" \
  --task-file /path/to/task.md \
  --session 0 \
  --window updash-task \
  --attach
```

Remote task, with the prompt transported through stdin and the remote tmux
client switched to the new window:

```bash
scripts/dispatch-task.sh \
  --host homeserver \
  --harness opencode \
  --model '<provider>/<exact-model-id>' \
  --project '$HOME/Projetos/updash' \
  --task-file /path/to/task.md \
  --session updash \
  --window task \
  --switch-client
```

If the remote preflight shows more than one attached client, repeat the launch
with the exact client tty selected by the user:

```bash
scripts/dispatch-task.sh \
  --host homeserver \
  --harness opencode \
  --model '<provider>/<exact-model-id>' \
  --project '$HOME/Projetos/updash' \
  --task-file /path/to/task.md \
  --session updash \
  --window task \
  --switch-client \
  --client-tty /dev/pts/0
```

Remote task on herdr (named session, new workspace, attach the dispatcher's
terminal):

```bash
scripts/dispatch-task.sh \
  --host oracle-desktop \
  --mux herdr \
  --harness pi \
  --model '<provider>/<exact-model-id>' \
  --project '$HOME/Projetos/updash' \
  --task-file /path/to/task.md \
  --session updash \
  --window task \
  --attach
```

Use `--dry-run` first when the target, command mapping, or tmux/herdr reuse is
new. The launcher is target-side and portable across macOS and Linux; remote
invocation must use a skill version already synchronized on that host.
