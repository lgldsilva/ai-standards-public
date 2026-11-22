#!/usr/bin/env bash
# sync-agentic-stack.sh — Sync 6-layer AI agent stack to a remote homelab.
# (Maintainer-oriented: depends on the `ai-auth` relay CLI, which ships outside
# this repo. Most adopters want bin/provision-remote.sh instead.)
set -euo pipefail
umask 077

REMOTE_HOST="${REMOTE_HOST:?REMOTE_HOST not set — target host alias}"
REMOTE_SSH="${REMOTE_SSH:?REMOTE_SSH not set — ssh alias}"
# Shared repo: no hardcoded machine paths. REMOTE_USER/REMOTE_HOME are detected
# over ssh in main(); explicit env vars still win for offline/edge cases.
REMOTE_USER_OVERRIDE="${REMOTE_USER:-}"
REMOTE_HOME_OVERRIDE="${REMOTE_HOME:-}"
REMOTE_USER=""
REMOTE_HOME=""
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
    --host) REMOTE_HOST="$2"; REMOTE_SSH="$2"; SSH_CMD="ssh $2"; shift 2 ;;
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
  "$@" </dev/null
}

run_remote() {
  if $DRY_RUN; then
    warn "[DRY-RUN] remote: $*"
    return 0
  fi
  cmd "ssh $REMOTE_HOST: $*"
  # -n redirects ssh stdin from /dev/null so it does NOT drain the enclosing
  # while-read loop's stream (classic bug: loops over `read` that run ssh inside
  # exit after the first item because ssh consumed the rest of stdin).
  ssh -n "$REMOTE_HOST" "$@"
}

rewrite_path() {
  # $LOCAL_HOME/... → $REMOTE_HOME/... (homes differ across machines)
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

  # A remote set up by `ai-auth setup` holds relay bundles (no .git). rsync
  # would turn every file into a local edit of the bundle (.bak churn on the
  # next update), so it is updated through the relay instead: ai-standards,
  # dotfiles-scripts and opencode-config alike. Clones keep the rsync below.
  # The probe is read-only, so it runs in --dry-run too.
  if ssh -n "$REMOTE_HOST" "test ! -e '$remote_standards/.git' && PATH=\"\$HOME/.local/bin:\$PATH\" command -v ai-auth >/dev/null"; then
    info "Remote holds relay bundles — ai-auth setup --update (no rsync)"
    run_remote "PATH=\"\$HOME/.local/bin:\$PATH\" ai-auth setup --update --only bundles,bootstrap </dev/null" \
      || warn "ai-auth setup --update failed on the remote"
    return 0
  fi

  # Ensure remote mirrors origin/main cleanly. The rsync below is the source of
  # truth for file content; git here only needs to mirror origin/main so future
  # `git status`/pulls stay consistent. Use fetch + reset --hard instead of
  # pull --rebase: pull FAILS when a prior rsync left unstaged changes (e.g. a
  # locally-modified file not yet committed), silently desyncing the remote git
  # state behind the rsync'd files. reset --hard discards those (they get
  # re-created by rsync) and aligns cleanly. Untracked files (ref/...) are NOT
  # touched by reset --hard, so they survive.
  info "Ensuring ai-standards repo on remote (fetch + reset --hard origin/main)..."
  run_remote bash -c "'if [[ -d $remote_standards/.git ]]; then cd $remote_standards && git fetch origin 2>&1 | tail -2; git reset --hard origin/main 2>&1 | tail -2; else echo \"NOT A GIT REPO — will rsync\"; fi'"

  # Rsync local ai-standards to remote (keep .git in sync)
  info "Rsyncing ai-standards..."
  run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
    --filter "exclude .git" \
    --filter "exclude .gitignore" \
    "$local_standards/" "$REMOTE_HOST:$remote_standards/"

  # 1b. Mirror do repo opencode-config (matriz/presets/testes) no remote.
  # Sem isso, model-matrix.py/generate-presets.py/tests ficavam presos na
  # versao antiga em cada maquina (so opencode.json/skills/keys sincronizavam).
  # reset --hard alinha com origin/main; arquivos gitignored (opencode.json,
  # .provider-status.json, caches) nao sao tocados.
  local remote_oc="$REMOTE_HOME/.config/opencode"
  info "Ensuring opencode-config repo on remote (fetch + reset --hard origin/main)..."
  run_remote bash -c "'if [[ -d $remote_oc/.git ]]; then cd $remote_oc && git fetch origin 2>&1 | tail -2; git reset --hard origin/main 2>&1 | tail -2; else echo \"NOT A GIT REPO — pulando mirror opencode-config\"; fi'"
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
        # -n is mandatory: without it, when $remote_path_abs is already a symlink
        # to a directory, ln dereferences it and creates the link INSIDE the
        # target dir (skills/<name>/<name> → itself). Same flag as sync-agents.sh.
        run_remote bash -c "'ln -sfn \"$remote_target\" \"$remote_path_abs\" 2>/dev/null || true'"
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
    ((++count))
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

  # 3a: opencode.json — path rewrite + MERGE SELETIVO (nao sobrescreve cegamente).
  # O config pode carregar providers/plugins que existem SO no host de destino
  # (ex.: zai-coding-plan + plugin dynamic-custom-providers no homeserver).
  # Regra: fonte local vence em tudo, EXCETO providers (uniao — provider
  # so-do-host preservado; conflito = fonte vence) e plugin/plugins (uniao com
  # dedupe). Backup com timestamp no remote; escrita atomica (.tmp + mv).
  # Merge via arquivos temp 600 (conteudo carrega segredos — nunca em argv/logs).
  # Modelado no 3e (Cursor cli-config.json selective merge).
  if [[ -f "$LOCAL_HOME/.config/opencode/opencode.json" ]]; then
    info "Syncing opencode.json (path rewrite + selective merge)..."
    if ! $DRY_RUN; then
      local merge_py="$LOCAL_HOME/.config/ai-standards/scripts/merge-config-union.py"
      local oc_remote_path="$REMOTE_HOME/.config/opencode/opencode.json"
      local tmp_l tmp_r tmp_m merge_out
      tmp_l=$(mktemp); tmp_r=$(mktemp); tmp_m=$(mktemp)
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.config/opencode/opencode.json" > "$tmp_l"
      ssh "$REMOTE_HOST" "cat '$oc_remote_path'" > "$tmp_r" 2>/dev/null || true
      if command -v python3 >/dev/null 2>&1 && [[ -f "$merge_py" ]]; then
        if merge_out=$(python3 "$merge_py" --keys providers --arrays plugin,plugins "$tmp_l" "$tmp_r" "$tmp_m"); then
          info "merge: $merge_out"
          ssh "$REMOTE_HOST" "cp '$oc_remote_path' '$oc_remote_path.bak.$(date +%Y%m%d%H%M%S)' 2>/dev/null || true"
          ssh "$REMOTE_HOST" "cat > '$oc_remote_path.tmp' && mv '$oc_remote_path.tmp' '$oc_remote_path'" < "$tmp_m"
          log "opencode.json merged + synced (host-only providers/plugins preserved)"
        else
          err "opencode.json merge failed — remote left untouched"
        fi
      else
        warn "python3 or merge-config-union.py missing — opencode.json left untouched on remote"
      fi
      rm -f "$tmp_l" "$tmp_r" "$tmp_m"
    else
      warn "[DRY-RUN] opencode.json selective merge"
    fi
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

  # 3e: Cursor cli-config.json — MERGE SELETIVO (não sobrescreve cegamente).
  # cli-config.json carrega estado machine-specific: model/selectedModel/
  # modelSelectionHistory (picker de modelos), serverConfigCache/authInfo (sessão),
  # *Cache (feature flags/stats). Propagar esses entre máquinas trava o picker e
  # invalida a sessão — sintoma: "sumiram os modelos" / troca não gruda. Só
  # mesclamos chaves seguras de preferência+wiring (paths reescritos), preservando
  # o estado machine-specific do remote. Modelado no wire_json_statusline.
  if [[ -f "$LOCAL_HOME/.cursor/cli-config.json" ]]; then
    info "Syncing Cursor cli-config.json (selective merge — preserves remote model/auth)…"
    if ! $DRY_RUN; then
      if ! command -v jq >/dev/null 2>&1; then
        warn "Local jq missing — skipping cli-config.json merge (would clobber remote state)"
      elif ! ssh "$REMOTE_HOST" "command -v jq >/dev/null 2>&1" 2>/dev/null; then
        warn "Remote jq missing — skipping cli-config.json merge"
      else
        # 1) fetch remote current state (machine-specific blocks we must preserve)
        local remote_cc remote_tmp local_cc merged
        remote_cc="$(ssh "$REMOTE_HOST" "cat '$REMOTE_HOME/.cursor/cli-config.json' 2>/dev/null" || true)"
        # 2) local config with Local→Remote path rewrite
        local_cc="$(sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.cursor/cli-config.json")"
        # 3) merge: remote base + SAFE keys only from local (deep merge via jq *)
        #    NUNCA propagar: model*, serverConfigCache, authInfo, *Cache
        if merged="$(jq -s '.[0] as $r | .[1] | {statusLine,editor,display,notifications,hints,network,approvalMode,sandbox,showSandboxIntro,modelSlashCommands,rewind} | with_entries(select(.value != null)) as $s | $r * $s' \
            <(printf '%s' "$remote_cc") <(printf '%s' "$local_cc"))"; then
          # 4) backup remote + write merged (atomic via .tmp + mv)
          ssh "$REMOTE_HOST" "cp '$REMOTE_HOME/.cursor/cli-config.json' '$REMOTE_HOME/.cursor/cli-config.json.bak.$(date +%Y%m%d%H%M%S)' 2>/dev/null; cat > '$REMOTE_HOME/.cursor/cli-config.json.tmp' && mv '$REMOTE_HOME/.cursor/cli-config.json.tmp' '$REMOTE_HOME/.cursor/cli-config.json'" <<< "$merged"
          log "Cursor cli-config.json merged (preferences+wiring only; model/auth preserved)"
        else
          err "Cursor cli-config.json merge failed (jq) — remote left untouched"
        fi
      fi
    else
      warn "[DRY-RUN] Cursor cli-config.json selective merge"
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
# NEVER echo/log key values — pipe auth.json via stdin to distribute-keys.py
###############################################################################
step_4_sync_auth() {
  should_run "4" || return 0
  info "=== Step 4: Distribute API keys ==="

  local auth_src="$LOCAL_HOME/.local/share/opencode/auth.json"
  local auth_dst="$REMOTE_HOME/.local/share/opencode/auth.json"
  local dist_local="$LOCAL_HOME/.config/ai-standards/scripts/distribute-keys.py"
  local dist_remote="$REMOTE_HOME/.config/ai-standards/scripts/distribute-keys.py"

  if [[ ! -f "$auth_src" ]]; then
    warn "Local auth.json not found at $auth_src — skipping"
    return 0
  fi

  if [[ ! -f "$dist_local" ]]; then
    err "distribute-keys.py missing at $dist_local"
    return 1
  fi

  # 4a. LOCAL distribution (always — even with --no-remote)
  info "Distributing keys locally..."
  if $DRY_RUN; then
    python3 "$dist_local" --dry-run < "$auth_src" || true
  else
    # stdin only — never put key values on argv
    if ! python3 "$dist_local" < "$auth_src"; then
      err "Local key distribution failed"
      return 1
    fi
    # Validate codex config loads (name field required)
    if command -v codex &>/dev/null; then
      if ! codex features list &>/dev/null; then
        err "codex config broken after key distribution — check ~/.codex/config.toml"
        return 1
      fi
      log "codex config OK after distribution"
    fi
  fi

  if $NO_REMOTE; then
    warn "Skipping remote key distribution (--no-remote)"
    return 0
  fi

  # 4b. Ensure remote has distribute-keys.py (step 1 may not have run)
  info "Ensuring distribute-keys.py on remote..."
  if $DRY_RUN; then
    warn "[DRY-RUN] Would scp distribute-keys.py → remote"
  else
    ssh "$REMOTE_HOST" "mkdir -p '$REMOTE_HOME/.config/ai-standards/scripts'"
    scp -q "$dist_local" "$REMOTE_HOST:$dist_remote"
    ssh "$REMOTE_HOST" "chmod 700 '$dist_remote'"
  fi

  # 4c. Sync auth.json (scp over SSH — no key values on argv/logs)
  info "Syncing auth.json to remote..."
  if $DRY_RUN; then
    warn "[DRY-RUN] Would scp auth.json → $auth_dst (mode 600)"
  else
    ssh "$REMOTE_HOST" "mkdir -p '$(dirname "$auth_dst")'"
    scp -q "$auth_src" "$REMOTE_HOST:${auth_dst}.tmp"
    ssh "$REMOTE_HOST" "chmod 600 '${auth_dst}.tmp' && mv '${auth_dst}.tmp' '$auth_dst'"
    local n_entries
    n_entries=$(python3 -c "import json; print(len(json.load(open('$auth_src'))))")
    log "auth.json synced ($n_entries entries, mode 600)"
  fi

  # 4d. Remote distribution: read remote auth.json via stdin pipe to distribute-keys.py
  # Keys never appear in argv — only in the SSH encrypted stream / local stdin
  info "Distributing keys on remote..."
  if $DRY_RUN; then
    warn "[DRY-RUN] Would: ssh cat auth.json | python3 distribute-keys.py"
    return 0
  fi

  # Run distribute-keys.py ON the remote, reading local auth from its own copy
  local remote_out
  if ! remote_out=$(ssh "$REMOTE_HOST" "python3 '$dist_remote' < '$auth_dst'" 2>&1); then
    err "Remote key distribution failed"
    echo "$remote_out" >&2
    return 1
  fi
  echo "$remote_out"
  log "Remote key distribution complete"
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
# STEP 6: Sync pi (extensions + agents + prompts + settings)
# Idempotent and conditional: only runs if the remote has ~/.pi/agent/ (i.e. pi
# is installed there). Skills are handled by step 2 (~/.agents/skills); this
# step covers pi-specific resources: the subagent/plan-mode extensions, the
# workflow prompts, the transformed subagent .md files (regenerated on the
# remote from the ai-standards canonical source via opencode-to-pi-agent.py),
# and settings.json (with Local→Remote path rewrite like kilo.jsonc).
###############################################################################
step_6_sync_pi() {
  should_run "6" || return 0
  info "=== Step 6: Sync pi ==="

  if $NO_REMOTE; then
    warn "Skipping pi sync (--no-remote)"
    return 0
  fi

  # Guard: nothing to do if pi is not installed on the remote.
  if ! ssh "$REMOTE_HOST" "test -d '$REMOTE_HOME/.pi/agent'" 2>/dev/null; then
    warn "pi not present on remote ($REMOTE_HOST:~/.pi/agent missing) — skipping pi sync"
    return 0
  fi

  local remote_pi="$REMOTE_HOME/.pi/agent"
  local transformer_remote="$REMOTE_HOME/.config/ai-standards/scripts/opencode-to-pi-agent.py"
  local agents_src_remote="$REMOTE_HOME/.config/ai-standards/agents"

  # 6a. extensions (subagent, plan-mode, ai-memory) — static TS, rsync from local
  # install. -L follows symlinks so managed extensions (ai-memory → ai-standards/
  # pi-extensions/ai-memory) ship as real content rather than breaking as symlinks
  # on the remote where the source path doesn't exist.
  info "Syncing pi extensions..."
  if [[ -d "$LOCAL_HOME/.pi/agent/extensions" ]]; then
    run_cmd rsync $RSYNC_OPTS -L -e "ssh" --delete \
      "$LOCAL_HOME/.pi/agent/extensions/" "$REMOTE_HOST:$remote_pi/extensions/"
  else
    warn "No local ~/.pi/agent/extensions to sync"
  fi

  # 6a-bis. ai-memory pi hooks (~/.local/share/ai-memory/hooks/pi/*.sh) — derived
  # from the opencode hooks with agent=pi. The ai-memory install itself is not
  # synced (it's a third-party package), but the pi/ hooks folder is ours and the
  # ai-memory extension can't fire without it. Conditional: only if present locally.
  if [[ -d "$LOCAL_HOME/.local/share/ai-memory/hooks/pi" ]]; then
    info "Syncing ai-memory pi hooks..."
    run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
      "$LOCAL_HOME/.local/share/ai-memory/hooks/pi/" \
      "$REMOTE_HOST:$REMOTE_HOME/.local/share/ai-memory/hooks/pi/"
    # Shared _lib.sh (one level up) — sourced by every harness hook via ../_lib.sh.
    # Some remotes only ship the lib/ PowerShell folder, not the POSIX _lib.sh.
    if [[ -f "$LOCAL_HOME/.local/share/ai-memory/hooks/_lib.sh" ]]; then
      run_cmd rsync $RSYNC_OPTS -e "ssh" \
        "$LOCAL_HOME/.local/share/ai-memory/hooks/_lib.sh" \
        "$REMOTE_HOST:$REMOTE_HOME/.local/share/ai-memory/hooks/_lib.sh"
    fi
    # hook.env (URL + AUTH_TOKEN, mode 600) — the pi extension reads it via
    # loadHookEnv(); without it the hooks POST unauthenticated and the server
    # rejects. Deploy like auth.json (step 4): scp over SSH, never on argv/logs.
    if [[ -f "$LOCAL_HOME/.local/share/ai-memory/hook.env" ]]; then
      info "Deploying ai-memory hook.env (mode 600)..."
      if ! $DRY_RUN; then
        ssh "$REMOTE_HOST" "mkdir -p '$REMOTE_HOME/.local/share/ai-memory'"
        scp -q "$LOCAL_HOME/.local/share/ai-memory/hook.env" "$REMOTE_HOST:$REMOTE_HOME/.local/share/ai-memory/hook.env.tmp"
        ssh "$REMOTE_HOST" "chmod 600 '$REMOTE_HOME/.local/share/ai-memory/hook.env.tmp' && mv '$REMOTE_HOME/.local/share/ai-memory/hook.env.tmp' '$REMOTE_HOME/.local/share/ai-memory/hook.env'"
        log "ai-memory hook.env deployed (mode 600)"
      else
        warn "[DRY-RUN] ai-memory hook.env"
      fi
    fi
  fi

  # 6b. workflow prompts (implement, scout-and-plan, implement-and-review).
  info "Syncing pi prompts..."
  if [[ -d "$LOCAL_HOME/.pi/agent/prompts" ]]; then
    run_cmd rsync $RSYNC_OPTS -e "ssh" --delete \
      "$LOCAL_HOME/.pi/agent/prompts/" "$REMOTE_HOST:$remote_pi/prompts/"
  fi

  # 6c. Regenerate subagent .md files ON the remote from the canonical source,
  # mirroring what sync-agents.sh does locally. Keeps the transform logic in one
  # place (opencode-to-pi-agent.py) and avoids shipping pre-generated files that
  # would drift if edited only on one side.
  info "Regenerating pi agents on remote..."
  if ! ssh "$REMOTE_HOST" "test -d '$agents_src_remote'" 2>/dev/null; then
    warn "Remote ai-standards/agents/ missing — run step 1 first"
  elif ! ssh "$REMOTE_HOST" "test -f '$transformer_remote'" 2>/dev/null; then
    warn "Remote transformer missing ($transformer_remote) — run step 1 first"
  else
    run_remote bash -c "'mkdir -p \"$remote_pi/agents\" && for f in \"$agents_src_remote\"/*.md; do python3 \"$transformer_remote\" \"\$f\" -o \"$remote_pi/agents/\$(basename \"\$f\")\"; done'"
    log "Remote pi agents regenerated"
  fi

  # 6d. settings.json with Local→Remote path rewrite (like kilo.jsonc in step 3b).
  # Selective merge: settings.json is a local file on every host (pi-config/README.md),
  # so per-host fields stay; a missing or invalid remote just takes the source.
  info "Syncing pi settings.json (path rewrite + per-host fields kept)..."
  if [[ -f "$LOCAL_HOME/.pi/agent/settings.json" ]]; then
    if ! $DRY_RUN; then
      local merge_py6d="$LOCAL_HOME/.config/ai-standards/scripts/merge-config-union.py"
      local pi_settings_remote="$remote_pi/settings.json"
      local tmp_l6d tmp_r6d tmp_m6d merge_out6d
      tmp_l6d=$(mktemp); tmp_r6d=$(mktemp); tmp_m6d=$(mktemp)
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.pi/agent/settings.json" > "$tmp_l6d"
      ssh "$REMOTE_HOST" "cat '$pi_settings_remote'" > "$tmp_r6d" 2>/dev/null || true
      if command -v python3 >/dev/null 2>&1 && [[ -f "$merge_py6d" ]]; then
        if merge_out6d=$(python3 "$merge_py6d" --keys "" \
             --keep-remote defaultProvider,defaultModel,defaultThinkingLevel,defaultProjectTrust,packages,deviceId,lastChangelogVersion \
             "$tmp_l6d" "$tmp_r6d" "$tmp_m6d"); then
          info "merge: $merge_out6d"
          ssh "$REMOTE_HOST" "cat > '$pi_settings_remote.tmp' && mv '$pi_settings_remote.tmp' '$pi_settings_remote'" < "$tmp_m6d"
          log "pi settings.json merged + synced (per-host fields preserved)"
        else
          err "pi settings.json merge failed — remote left untouched"
        fi
      else
        warn "python3 or merge-config-union.py missing — settings.json left untouched on remote"
      fi
      rm -f "$tmp_l6d" "$tmp_r6d" "$tmp_m6d"
    else
      warn "[DRY-RUN] pi settings.json selective merge"
    fi
  fi

  # 6e. auth.json (provider credentials: OAuth tokens + apiKeys) — the file pi
  # reads to show providers as "linked" and to authenticate requests. WITHOUT it
  # the remote shows 0-1 providers linked even though settings.json is correct.
  # Contains secrets (apiKeys) — deploy like hook.env: scp over SSH, mode 600,
  # never expose on argv/logs.
  info "Deploying pi auth.json (provider credentials, mode 600)..."
  if [[ -f "$LOCAL_HOME/.pi/agent/auth.json" ]]; then
    if ! $DRY_RUN; then
      scp -q "$LOCAL_HOME/.pi/agent/auth.json" "$REMOTE_HOST:$remote_pi/auth.json.tmp"
      ssh "$REMOTE_HOST" "chmod 600 '$remote_pi/auth.json.tmp' && mv '$remote_pi/auth.json.tmp' '$remote_pi/auth.json'"
      log "pi auth.json deployed (mode 600)"
    else
      warn "[DRY-RUN] pi auth.json"
    fi
  else
    warn "No local ~/.pi/agent/auth.json to sync"
  fi

  # 6f. models-store.json (cached model catalog) — keeps the provider/model list
  # consistent across machines; without it the remote shows a stale/partial list.
  info "Syncing pi models-store.json..."
  if [[ -f "$LOCAL_HOME/.pi/agent/models-store.json" ]]; then
    run_cmd rsync $RSYNC_OPTS -e "ssh" \
      "$LOCAL_HOME/.pi/agent/models-store.json" "$REMOTE_HOST:$remote_pi/models-store.json"
  fi

  # 6g. models.json (custom providers: kilo-gateway, alibaba, ollama, etc.) —
  # declares OpenAI/Anthropic-compatible backends not shipped as built-in.
  # MERGE SELETIVO (merge-config-union.py): a fonte vence, mas providers que
  # existem SO no host (ex.: cursor/cursor-acp/antigravity/qwen-token-plan no
  # homeserver) sao preservados — antes era rsync cego e apagava tudo.
  # Backup com timestamp no remote; escrita atomica (.tmp + mv). Sem path
  # rewrite (comportamento historico: sync verbatim).
  # NOTE: provider apiKey fields may reference LOCAL paths (e.g. kilo-gateway
  # reads ~/.local/share/kilo/auth.json via a python one-liner). Those commands
  # silently no-op on remotes where the source file is absent — pi just marks the
  # provider unavailable, no crash. Safe to sync verbatim.
  info "Syncing pi models.json (custom providers, selective merge)..."
  if [[ -f "$LOCAL_HOME/.pi/agent/models.json" ]]; then
    if ! $DRY_RUN; then
      local merge_py6="$LOCAL_HOME/.config/ai-standards/scripts/merge-config-union.py"
      local pi_models_remote="$remote_pi/models.json"
      local tmp_l6 tmp_r6 tmp_m6 merge_out6
      tmp_l6=$(mktemp); tmp_r6=$(mktemp); tmp_m6=$(mktemp)
      cp "$LOCAL_HOME/.pi/agent/models.json" "$tmp_l6"
      ssh "$REMOTE_HOST" "cat '$pi_models_remote'" > "$tmp_r6" 2>/dev/null || true
      if command -v python3 >/dev/null 2>&1 && [[ -f "$merge_py6" ]]; then
        if merge_out6=$(python3 "$merge_py6" --keys providers "$tmp_l6" "$tmp_r6" "$tmp_m6"); then
          info "merge: $merge_out6"
          ssh "$REMOTE_HOST" "cp '$pi_models_remote' '$pi_models_remote.bak.$(date +%Y%m%d%H%M%S)' 2>/dev/null || true"
          ssh "$REMOTE_HOST" "cat > '$pi_models_remote.tmp' && mv '$pi_models_remote.tmp' '$pi_models_remote'" < "$tmp_m6"
          log "pi models.json merged + synced (host-only providers preserved)"
        else
          err "pi models.json merge failed — remote left untouched"
        fi
      else
        warn "python3 or merge-config-union.py missing — models.json left untouched on remote"
      fi
      rm -f "$tmp_l6" "$tmp_r6" "$tmp_m6"
    else
      warn "[DRY-RUN] pi models.json selective merge"
    fi
  else
    warn "No local ~/.pi/agent/models.json to sync"
  fi

  # 6h. presets.json (named model+thinking+tools bundles: plan/implement/fast/
  # explore/…). Without it /preset and Ctrl+P cycling lose every preset.
  info "Syncing pi presets.json..."
  if [[ -f "$LOCAL_HOME/.pi/agent/presets.json" ]]; then
    run_cmd rsync $RSYNC_OPTS -e "ssh" \
      "$LOCAL_HOME/.pi/agent/presets.json" "$REMOTE_HOST:$remote_pi/presets.json"
  else
    warn "No local ~/.pi/agent/presets.json to sync"
  fi

  # 6i. mcp.json (MCP servers: ai-memory, semidx, zai-mcp-server, …) — pi's own
  # MCP config. Local semidx command paths are under $LOCAL_HOME (e.g.
  # $LOCAL_HOME/.local/bin/semidx), so apply the same Local→Remote path rewrite
  # as settings.json (6d). Contains the ai-memory bearer token — deploy over SSH
  # like auth.json (mode 600), never on argv/logs.
  info "Deploying pi mcp.json (MCP servers, with path rewrite, mode 600)..."
  if [[ -f "$LOCAL_HOME/.pi/agent/mcp.json" ]]; then
    if ! $DRY_RUN; then
      sed "s|$LOCAL_HOME|$REMOTE_HOME|g" "$LOCAL_HOME/.pi/agent/mcp.json" | \
        ssh "$REMOTE_HOST" "cat > '$remote_pi/mcp.json' && chmod 600 '$remote_pi/mcp.json'"
      log "pi mcp.json deployed with path rewrite (mode 600)"
    else
      warn "[DRY-RUN] pi mcp.json with path rewrite"
    fi
  else
    warn "No local ~/.pi/agent/mcp.json to sync"
  fi

  # 6j. npm packages (the settings.json `packages` array: pi-subagent-workflows,
  # @vigolium/piolium, pi-mcp-adapter, pi-web-access, context-mode). Without
  # these installed under ~/.pi/agent/npm/, the extensions/skills they ship are
  # invisible and pi logs missing-package warnings on startup.
  # Idempotent: writes package.json then runs `npm install` (npm skips unchanged
  # deps). Slow on first run (~60s); quiet on subsequent runs.
  info "Installing pi npm packages on remote..."
  if [[ -f "$LOCAL_HOME/.pi/agent/npm/package.json" ]]; then
    if ! $DRY_RUN; then
      ssh "$REMOTE_HOST" "mkdir -p '$remote_pi/npm'"
      scp -q "$LOCAL_HOME/.pi/agent/npm/package.json" "$REMOTE_HOST:$remote_pi/npm/package.json"
      # --legacy-peer-deps: context-mode pulls better-sqlite3 which has peer-dep
      # conflicts on some node versions; the flag is harmless when not needed.
      run_remote bash -c "'cd \"$remote_pi/npm\" && npm install --no-audit --no-fund --legacy-peer-deps'" \
        && log "pi npm packages installed" \
        || warn "pi npm install had errors (check remote $remote_pi/npm)"
    else
      warn "[DRY-RUN] pi npm install"
    fi
  else
    warn "No local ~/.pi/agent/npm/package.json to sync"
  fi
}

###############################################################################
# STEP 7: Verify
###############################################################################
step_7_verify() {
  should_run "7" || return 0
  info "=== Step 7: Verify ==="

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

  # Check pi agent config on remote
  info "Checking pi agent config..."
  for f in \
    ".pi/agent/settings.json" \
    ".pi/agent/models.json" \
    ".pi/agent/presets.json" \
    ".pi/agent/mcp.json" \
    ".pi/agent/auth.json" \
    ".pi/agent/npm/package.json"
  do
    if ssh "$REMOTE_HOST" "test -f '$REMOTE_HOME/$f'" 2>/dev/null; then
      log "  PI OK: $f"
    else
      warn "  PI MISSING: $f"
      ((exit_code++))
    fi
  done

  # Check pi agents dir
  if ssh "$REMOTE_HOST" "test -d '$REMOTE_HOME/.pi/agent/agents'" 2>/dev/null; then
    local pi_agents
    pi_agents=$(ssh "$REMOTE_HOST" "ls -1 '$REMOTE_HOME/.pi/agent/agents' 2>/dev/null | wc -l | tr -d ' '" 2>/dev/null || echo "0")
    log "  PI agents: $pi_agents"
  else
    warn "  PI DIR MISSING: .pi/agent/agents"
    ((exit_code++))
  fi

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
  # Detect remote user/home instead of hardcoding (repo is shared across machines).
  if $NO_REMOTE; then
    REMOTE_USER="${REMOTE_USER_OVERRIDE:-$USER}"
    REMOTE_HOME="${REMOTE_HOME_OVERRIDE:-$LOCAL_HOME}"
  else
    local detected
    detected="$(ssh -n -o ConnectTimeout=8 "$REMOTE_SSH" 'printf "%s:%s" "$USER" "$HOME"' 2>/dev/null || true)"
    REMOTE_USER="${REMOTE_USER_OVERRIDE:-${detected%%:*}}"
    REMOTE_HOME="${REMOTE_HOME_OVERRIDE:-${detected#*:}}"
  fi
  if [[ -z "$REMOTE_USER" || "$REMOTE_HOME" != /* ]]; then
    err "Could not detect remote user/home via 'ssh $REMOTE_SSH'. Set REMOTE_USER/REMOTE_HOME explicitly."
    exit 1
  fi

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
  step_6_sync_pi
  step_7_verify

  echo
  if $DRY_RUN; then
    echo -e "${YELLOW}Dry-run complete. Run without --dry-run to apply.${NC}"
  else
    echo -e "${GREEN}Sync complete!${NC}"
  fi
}

main "$@"
