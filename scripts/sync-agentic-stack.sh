#!/usr/bin/env bash
# sync-agentic-stack.sh — Sync 6-layer AI agent stack to remote homelab
set -euo pipefail
umask 077

REMOTE_USER="owner"
REMOTE_HOST="homeserver"
REMOTE_SSH="homeserver"
REMOTE_HOME="/home/owner"
LOCAL_HOME="$HOME"
SCRIPT_NAME=$(basename "$0")
DRY_RUN=false
NO_REMOTE=false
ONLY_STEP=""
SKIP_STEPS=""
VERBOSE=false
SSH_CMD="ssh $REMOTE_HOST"
RSYNC_OPTS="-rlptD --no-group"

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; RSYNC_OPTS="$RSYNC_OPTS --dry-run"; shift ;;
    --no-remote) NO_REMOTE=true; shift ;;
    --only-step|--only) ONLY_STEP="$2"; shift 2 ;;
    --skip-step|--skip) SKIP_STEPS="$SKIP_STEPS $2"; shift 2 ;;
    --verbose) VERBOSE=true; shift ;;
    --help) echo "Usage: $SCRIPT_NAME [--dry-run] [--no-remote] [--only-step N|--only N] [--skip-step N|--skip N] [--verbose]"; exit 0 ;;
    *) echo "Unknown: $1"; exit 1 ;;
  esac
done

# Colors
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'

log()  { echo -e "${GREEN}[✓]${NC} $*"; }
warn() { echo -e "${YELLOW}[!]${NC} $*"; }
err()  { echo -e "${RED}[✗]${NC} $*"; }
info() { echo -e "${CYAN}[i]${NC} $*"; }
cmd()  { if $VERBOSE; then echo -e "${CYAN}  →${NC} $*"; fi; }

should_run() {
  local step="$1"
  # --skip takes precedence: if step is in SKIP_STEPS, skip it
  for s in $SKIP_STEPS; do
    [[ "$s" == "$step" ]] && return 1
  done
  # --only: only run if step matches
  [[ -z "$ONLY_STEP" ]] && return 0
  [[ "$ONLY_STEP" == "$step" ]] && return 0
  return 1
}

run_cmd() {
  if $DRY_RUN; then
    warn "[DRY-RUN] $*"
    return 0
  fi
  cmd "$*"
  "$@"
}

run_remote() {
  if $DRY_RUN; then
    warn "[DRY-RUN] remote: $*"
    return 0
  fi
  cmd "ssh $REMOTE_HOST: $*"
  ssh "$REMOTE_HOST" "$@"
}

rewrite_path() {
  # /Users/tester/... → /home/owner/...
  echo "$1" | sed "s|^$LOCAL_HOME|$REMOTE_HOME|g"
}

dry_prefix() {
  $DRY_RUN && echo "[DRY-RUN] " || echo ""
}

###############################################################################
# STEP 0: Validate
###############################################################################
step_0_validate() {
  should_run "0" || return 0
  info "=== Step 0: Validate ==="

  local errors=0

  # Local checks
  for d in "$LOCAL_HOME/.agents/skills" "$LOCAL_HOME/.config/opencode/skills" "$LOCAL_HOME/.config/ai-standards"; do
    if [[ ! -d "$d" ]]; then
      err "Local dir missing: $d"; ((errors++))
    else
      log "Local dir OK: $d"
    fi
  done

  # Required tools
  for tool in rsync ssh; do
    if ! command -v "$tool" &>/dev/null; then
      err "Tool missing: $tool"; ((errors++))
    fi
  done

  # Remote connectivity
  if ! $NO_REMOTE; then
    if ssh "$REMOTE_HOST" "echo ok" 2>/dev/null | grep -q ok; then
      log "Remote connectivity OK ($REMOTE_HOST)"
    else
      err "Cannot reach $REMOTE_HOST"
      warn "Use --no-remote to skip remote operations"
      ((errors++))
    fi
  fi

  if [[ $errors -gt 0 ]]; then
    err "$errors validation error(s) — aborting"
    exit 1
  fi
}

###############################################################################
# STEP 1: Sync ai-standards repo
###############################################################################
step_1_sync_standards() {
  should_run "1" || return 0
  info "=== Step 1: Sync ai-standards ==="

  if $NO_REMOTE; then
    warn "Skipping remote sync (--no-remote)"
    return 0
  fi

  local remote_standards="$REMOTE_HOME/.config/ai-standards"
  local local_standards="$LOCAL_HOME/.config/ai-standards"

  # Ensure remote has the repo (or git pull)
  info "Ensuring ai-standards repo on remote..."
  run_remote bash -c "'if [[ -d $remote_standards/.git ]]; then cd $remote_standards && git pull --rebase 2>&1 | tail -3; else echo \"NOT A GIT REPO — will rsync\"; fi'"

  # Rsync local ai-standards to remote (keep .git in sync)
  info "Rsyncing ai-standards..."
  run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
    --filter "exclude .git" \
    --filter "exclude .gitignore" \
    "$local_standards/" "$REMOTE_HOST:$remote_standards/"
}

###############################################################################
# STEP 2: Sync skills
###############################################################################
step_2_sync_skills() {
  should_run "2" || return 0
  info "=== Step 2: Sync skills ==="

  local local_agents="$LOCAL_HOME/.agents/skills"
  local remote_agents="$REMOTE_HOME/.agents/skills"
  local local_opencode="$LOCAL_HOME/.config/opencode/skills"
  local remote_opencode="$REMOTE_HOME/.config/opencode/skills"

  # 2a. Sync opencode skills
  info "Syncing opencode skills..."
  if ! $NO_REMOTE; then
    run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
      "$local_opencode/" "$REMOTE_HOST:$remote_opencode/"
  fi

  # 2b. Sync ~/.agents/skills/ — handle symlinks with path rewriting
  info "Syncing agent skills with path rewriting..."
  local count=0

  while IFS= read -r skill; do
    [[ -z "$skill" ]] && continue
    local local_path="$local_agents/$skill"
    local remote_path_abs="$remote_agents/$skill"

    if [[ -L "$local_path" ]]; then
      # Symlink — read target, rewrite path, recreate on remote
      local target
      target=$(readlink "$local_path")
      local remote_target
      remote_target=$(rewrite_path "$target")

      if $DRY_RUN; then
        warn "[DRY-RUN] Symlink: $skill → $remote_target"
      elif $NO_REMOTE; then
        info "Local only: $skill (symlink → $target)"
      else
        run_remote bash -c "'ln -sf \"$remote_target\" \"$remote_path_abs\" 2>/dev/null || true'"
        log "Symlink: $skill → $remote_target"
      fi
    elif [[ -d "$local_path" ]]; then
      # Real directory — rsync
      if $NO_REMOTE; then
        info "Local only: $skill (dir)"
      else
        run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
          "$local_path/" "$REMOTE_HOST:$remote_path_abs/"
        log "Directory: $skill"
      fi
    fi
    ((count++))
  done < <(ls -1 "$local_agents" | grep -v '^\.')

  info "Processed $count skills"

  # 2c. Clean up remote skills not in local (but preserve ai-memory-* and codex-resume)
  if ! $NO_REMOTE && ! $DRY_RUN; then
    info "Cleaning remote skills not in local (preserving ai-memory-*, codex-resume)..."
    while IFS= read -r remote_skill; do
      [[ -z "$remote_skill" ]] && continue
      [[ "$remote_skill" == ai-memory-* ]] && continue
      [[ "$remote_skill" == codex-resume ]] && continue
      [[ "$remote_skill" == .* ]] && continue
      if [[ ! -e "$local_agents/$remote_skill" ]]; then
        run_remote bash -c "'rm -rf \"$remote_agents/$remote_skill\"'"
        warn "Removed stale remote skill: $remote_skill"
      fi
    done < <(ssh "$REMOTE_HOST" "ls -1 \"$remote_agents\" 2>/dev/null" | grep -v '^\.' || true)
  fi
}

###############################################################################
# STEP 3: Sync configs
###############################################################################
step_3_sync_configs() {
  should_run "3" || return 0
  info "=== Step 3: Sync configs ==="

  if $NO_REMOTE; then
    warn "Skipping remote config sync (--no-remote)"
    return 0
  fi

  # 3a: opencode.json — use cat to preserve JSON exactly
  if [[ -f "$LOCAL_HOME/.config/opencode/opencode.json" ]]; then
    info "Syncing opencode.json..."
    run_cmd bash -c "'cat \"$LOCAL_HOME/.config/opencode/opencode.json\" | ssh \"$REMOTE_HOST\" \"cat > $REMOTE_HOME/.config/opencode/opencode.json\"'"
  fi

  # 3b: kilo.jsonc — has paths + provider keys
  if [[ -f "$LOCAL_HOME/.config/kilo/kilo.jsonc" ]]; then
    info "Syncing kilo.jsonc (with path rewrite)..."
    # Read, rewrite paths, pipe to remote
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.config/kilo/kilo.jsonc" | \
        ssh "$REMOTE_HOST" "cat > $REMOTE_HOME/.config/kilo/kilo.jsonc"
      log "kilo.jsonc synced with path rewrite"
    else
      warn "[DRY-RUN] kilo.jsonc with path rewrite"
    fi
  fi

  # 3c: crush.json — has context_paths needing rewrite
  if [[ -f "$LOCAL_HOME/.config/crush/crush.json" ]]; then
    info "Syncing crush.json (with path rewrite)..."
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.config/crush/crush.json" | \
        ssh "$REMOTE_HOST" "cat > $REMOTE_HOME/.config/crush/crush.json"
      log "crush.json synced with path rewrite"
    else
      warn "[DRY-RUN] crush.json with path rewrite"
    fi
  fi

  # 3d: copilot-instructions.md — has @include path
  if [[ -f "$LOCAL_HOME/.copilot/copilot-instructions.md" ]]; then
    info "Syncing copilot-instructions.md..."
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.copilot/copilot-instructions.md" | \
        ssh "$REMOTE_HOST" "cat > $REMOTE_HOME/.copilot/copilot-instructions.md"
      log "copilot-instructions.md synced"
    else
      warn "[DRY-RUN] copilot-instructions.md"
    fi
  fi

  # 3e: Cursor cli-config.json — rewrite paths in instructions field
  if [[ -f "$LOCAL_HOME/.cursor/cli-config.json" ]]; then
    info "Syncing cursor cli-config.json..."
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.cursor/cli-config.json" | \
        ssh "$REMOTE_HOST" "cat > $REMOTE_HOME/.cursor/cli-config.json"
      log "cursor cli-config.json synced"
    else
      warn "[DRY-RUN] cursor cli-config.json"
    fi
  fi

  # 3f: Cursor rules (ai-standards.mdc)
  local cursor_rules="$LOCAL_HOME/.cursor/rules"
  if [[ -d "$cursor_rules" ]]; then
    info "Syncing cursor rules..."
    run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
      "$cursor_rules/" "$REMOTE_HOST:$REMOTE_HOME/.cursor/rules/"
  fi

  # 3g: Grok config.toml (if exists locally)
  if [[ -f "$LOCAL_HOME/.grok/config.toml" ]]; then
    info "Syncing grok config.toml..."
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.grok/config.toml" | \
        ssh "$REMOTE_HOST" "cat > $REMOTE_HOME/.grok/config.toml"
      log "grok config.toml synced"
    else
      warn "[DRY-RUN] grok config.toml"
    fi
  fi

  # 3h: Create agent skill symlink dirs that don't exist
  info "Ensuring agent skill dirs exist..."
  for dir in ".claude/skills" ".codex/skills" ".grok/skills" ".copilot/skills" ".config/crush/skills"; do
    run_remote bash -c "'mkdir -p \"$REMOTE_HOME/\$dir\"'"
  done
  # Cursor uses rules not skills — but ensure .cursor dir exists
  run_remote bash -c "'mkdir -p \"$REMOTE_HOME/.cursor/rules\"'"
}

###############################################################################
# STEP 4: Distribute API keys from auth.json to all per-CLI configs
# NEVER echo/log key values — pipes through python on the remote
###############################################################################
step_4_sync_auth() {
  should_run "4" || return 0
  info "=== Step 4: Distribute API keys ==="

  local auth_src="$LOCAL_HOME/.local/share/opencode/auth.json"
  local auth_dst="$REMOTE_HOME/.local/share/opencode/auth.json"
  local dist_script="$REMOTE_HOME/.config/ai-standards/scripts/distribute-keys.py"

  if [[ ! -f "$auth_src" ]]; then
    warn "Local auth.json not found at $auth_src — skipping"
    return 0
  fi

  if $NO_REMOTE; then
    warn "Skipping remote key distribution (--no-remote)"
    return 0
  fi

  # 4a. Sync auth.json itself (secure pipe via python3 — never echo key)
  info "Syncing auth.json to remote..."
  if $DRY_RUN; then
    warn "[DRY-RUN] Would pipe auth.json to $auth_dst (python3 read-from-stdin)"
  else
    python3 -c "
import json, subprocess, sys
with open('$auth_src') as f:
    data = json.load(f)
proc = subprocess.Popen(
    ['ssh', '$REMOTE_HOST', 'python3', '-c', '''
import json,sys,os
data = json.load(sys.stdin)
dst = os.path.expanduser(sys.argv[1])
os.makedirs(os.path.dirname(dst), exist_ok=True)
tmp = dst + '.tmp.' + str(os.getpid())
with open(tmp, 'w') as f:
    json.dump(data, f, indent=2)
os.chmod(tmp, 0o600)
os.rename(tmp, dst)
print(f\"OK: auth.json written to {dst}\")
''', '$auth_dst'],
    stdin=subprocess.PIPE, text=True
)
json.dump(data, proc.stdin)
proc.stdin.close()
ret = proc.wait()
if ret != 0:
    print('ERROR: auth.json sync failed (exit %d)' % ret, file=sys.stderr)
    sys.exit(1)
print('auth.json synced securely (%d keys)' % len(data))
"
  fi

  # 4b. Distribute keys to per-CLI config files via distribute-keys.py
  info "Distributing keys to per-CLI configs..."
  if ! ssh "$REMOTE_HOST" "test -f '$dist_script'" 2>/dev/null; then
    warn "distribute-keys.py not found on remote at $dist_script"
    warn "Run step 1 first to sync ai-standards, then step 4 again"
    return 1
  fi

  if $DRY_RUN; then
    warn "[DRY-RUN] Would run: cat auth.json | ssh $REMOTE_HOST python3 $dist_script"
    warn "[DRY-RUN] Would process: opencode.json, kilo.jsonc, crush.json"
    return 0
  fi

  # Pipe auth.json to remote python3 — keys go over stdin, never in argv
  python3 -c "
import json, subprocess, sys
with open('$auth_src') as f:
    data = json.load(f)
proc = subprocess.Popen(
    ['ssh', '$REMOTE_HOST', 'python3', '$dist_script'],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    text=True
)
json.dump(data, proc.stdin)
proc.stdin.close()
stdout, stderr = proc.communicate()
if proc.returncode != 0:
    print('ERROR: key distribution failed (exit %d)' % proc.returncode,
          file=sys.stderr)
    if stdout: print(stdout)
    if stderr: print(stderr, file=sys.stderr)
    sys.exit(1)
print(stdout.strip())
"
}

###############################################################################
# STEP 5: Sync MCP configs
###############################################################################
step_5_sync_mcp() {
  should_run "5" || return 0
  info "=== Step 5: Sync MCP configs ==="

  if $NO_REMOTE; then
    warn "Skipping MCP sync (--no-remote)"
    return 0
  fi

  # MCP configs are already part of opencode.json, but ensure
  # remote has the zai-mcp-server dependencies
  info "Ensuring MCP dependencies on remote..."
  run_remote bash -c "'which npx 2>/dev/null || echo \"WARN: npx not found — zai-mcp-server may not work\"'"

  # Verify remote MCP config in opencode.json
  info "Verifying remote MCP config..."
  run_remote bash -c "'python3 -c \"import json; c=json.load(open(\\\"$REMOTE_HOME/.config/opencode/opencode.json\\\")); mcp=list(c.get(\\\"mcpServers\\\",{}).keys()); print(\\\"MCP servers:\\\", mcp)\"'" 2>/dev/null || warn "Could not verify MCP config"
}

###############################################################################
# STEP 6: Verify
###############################################################################
step_6_verify() {
  should_run "6" || return 0
  info "=== Step 6: Verify ==="

  local exit_code=0

  # Compare skill counts
  local local_count
  local_count=$(ls -1 "$LOCAL_HOME/.agents/skills" | grep -v '^\.' | wc -l | tr -d ' ')
  info "Local skills: $local_count"

  if $NO_REMOTE; then
    warn "Skipping remote verification (--no-remote)"
    return 0
  fi

  # Remote skill count
  local remote_count
  remote_count=$(ssh "$REMOTE_HOST" "ls -1 '$REMOTE_HOME/.agents/skills' 2>/dev/null | grep -v '^\.' | wc -l | tr -d ' '" 2>/dev/null || echo "0")
  info "Remote skills: $remote_count"

  if [[ "$remote_count" -lt "$local_count" ]]; then
    warn "Remote has $remote_count skills vs local $local_count — some skills may need syncing"
  fi

  # Check key config files on remote
  info "Checking remote config files..."
  for f in \
    ".config/opencode/opencode.json" \
    ".config/kilo/kilo.jsonc" \
    ".config/crush/crush.json" \
    ".copilot/copilot-instructions.md" \
    ".cursor/cli-config.json" \
    ".cursor/rules/ai-standards.mdc" \
    ".local/share/opencode/auth.json"
  do
    if ssh "$REMOTE_HOST" "test -f '$REMOTE_HOME/$f'" 2>/dev/null; then
      log "  OK: $f"
    else
      warn "  MISSING: $f"
      ((exit_code++))
    fi
  done

  # Check key dirs on remote
  for d in ".agents/skills" ".claude/skills" ".codex/skills" ".grok/skills" ".config/crush/skills"; do
    if ssh "$REMOTE_HOST" "test -d '$REMOTE_HOME/$d'" 2>/dev/null; then
      log "  DIR OK: $d"
    else
      warn "  DIR MISSING: $d"
      ((exit_code++))
    fi
  done

  if [[ $exit_code -gt 0 ]]; then
    err "$exit_code verification check(s) failed"
  else
    log "All checks passed!"
  fi

  return $exit_code
}

###############################################################################
# Main
###############################################################################
main() {
  echo -e "${CYAN}════════════════════════════════════════════${NC}"
  echo -e "${CYAN}  Agentic Stack Sync${NC}"
  echo -e "${CYAN}  Local:  $LOCAL_HOME${NC}"
  echo -e "${CYAN}  Remote: $REMOTE_USER@$REMOTE_HOST${NC}"
  echo -e "${CYAN}  Dry-run: $DRY_RUN  No-remote: $NO_REMOTE  Only-step: ${ONLY_STEP:-all}  Skip-steps: ${SKIP_STEPS:-none}${NC}"
  echo -e "${CYAN}════════════════════════════════════════════${NC}"
  echo

  step_0_validate
  step_1_sync_standards
  step_2_sync_skills
  step_3_sync_configs
  step_4_sync_auth
  step_5_sync_mcp
  step_6_verify

  echo
  if $DRY_RUN; then
    echo -e "${YELLOW}Dry-run complete. Run without --dry-run to apply.${NC}"
  else
    echo -e "${GREEN}Sync complete!${NC}"
  fi
}

main "$@"
