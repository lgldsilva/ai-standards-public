#!/usr/bin/env bash
# check-aimemory-llm — Automated 5-tier failover & quota watchdog for ai-memory
#
# Source of truth: ~/.config/ai-standards/scripts/ai-memory-check-llm.sh
# Install (host running the ai-memory stack only — homeserver today):
#   ln -sfn ~/.config/ai-standards/scripts/ai-memory-check-llm.sh ~/.local/bin/check-aimemory-llm
# A symlink (not a copy) keeps it in sync with `ai-standards update`.
#
# Cascading Tiers (2026-11-15: Gemini direto removido — é faturado por token):
#   Tier 0: AI Gateway ai-bridge (glm-5.3-flash, rollback gemini-3.8-flash @ http://172.24.0.1:32125/v1) - assinatura, custo marginal zero
#   Tier 1: Groq             (qwen/qwen3.8-27b)            - free tier (~14.4k req/day)
#   Tier 2: OpenRouter Free  (google/gemma-4-31b-it:free)  - 50 req/day free; skipped while key is empty
#   Tier 3: Ollama Cloud     (gemma4:31b)                  - cloud fallback
#   Tier 4: Ollama Local     (lfm2.5:8b @ $OLLAMA_LOCAL_URL) - 100% offline
#
# Profiles: A=local B=cloud C=gemini D=groq E=openrouter
# Env overrides (also read from $DEPLOY_DIR/.env): GROQ_MODEL, OPENROUTER_MODEL
# Host overrides: AIMEM_DEPLOY_DIR, AIMEM_WATCHDOG_STATE, AIMEM_WATCHDOG_LOG,
#                 OLLAMA_LOCAL_URL (default http://203.0.113.100:11434/v1)
#
set -euo pipefail

DEPLOY_DIR="${AIMEM_DEPLOY_DIR:-$HOME/deploy/ai-memory}"
STATE_FILE="${AIMEM_WATCHDOG_STATE:-$HOME/.local/share/ai-memory/watchdog-state.json}"
LOG_FILE="${AIMEM_WATCHDOG_LOG:-$HOME/logs/aimemory-watchdog.log}"
LOCK_FILE="${TMPDIR:-/tmp}/check-aimemory-llm.lock"
OLLAMA_LOCAL_URL="${OLLAMA_LOCAL_URL:-http://203.0.113.100:11434/v1}"

if [ ! -f "$DEPLOY_DIR/.env" ]; then
  echo "check-aimemory-llm: $DEPLOY_DIR/.env not found — run on the host with the ai-memory stack (or set AIMEM_DEPLOY_DIR)." >&2
  exit 2
fi

export OLLAMA_LOCAL_MODEL="lfm2.5:8b"

mkdir -p "$(dirname "$STATE_FILE")" "$(dirname "$LOG_FILE")"

env_get() {
  # env_get KEY [default] — read a plain KEY=value line from the deploy .env
  local val=""
  val="$(grep -E "^$1=" "$DEPLOY_DIR/.env" 2>/dev/null | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || true)"
  echo "${val:-${2:-}}"
}

GROQ_MODEL="$(env_get GROQ_MODEL "qwen/qwen3.8-27b")"
OPENROUTER_MODEL="$(env_get OPENROUTER_MODEL "google/gemma-4-31b-it:free")"
CLOUD_MODEL="$(env_get OLLAMA_CLOUD_MODEL "gemma4:31b")"
GATEWAY_MODEL="$(env_get GATEWAY_MODEL "glm-5.3-flash")"
GATEWAY_BASE="$(env_get GATEWAY_BASE "http://172.24.0.1:32125/v1")"
GATEWAY_KEY="$(env_get GATEWAY_API_KEY "")"

log() {
  local msg
  msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$msg"
  echo "$msg" >> "$LOG_FILE"
}

notify_telegram() {
  local subject="$1"
  local body="$2"
  if command -v notify-telegram >/dev/null 2>&1; then
    notify-telegram "$subject" "$body" >> "$LOG_FILE" 2>&1 || log "WARN: Falha ao enviar notificacao Telegram"
  fi
}

# Prevent concurrent runs — flock on Linux; mkdir lock where flock is absent (macOS).
if command -v flock >/dev/null 2>&1; then
  exec 200>"$LOCK_FILE"
  flock -n 200 || { echo "Watchdog already running. Exiting."; exit 0; }
else
  mkdir "$LOCK_FILE.d" 2>/dev/null || { echo "Watchdog already running. Exiting."; exit 0; }
  trap 'rmdir "$LOCK_FILE.d" 2>/dev/null' EXIT
fi

get_active_profile() {
  local provider base
  provider="$(grep -E '^AI_MEMORY_LLM_PROVIDER=' "$DEPLOY_DIR/.env" | cut -d'=' -f2- | tr -d '"'\'' ' || echo '')"
  base="$(grep -E '^AI_MEMORY_LLM_BASE_URL=' "$DEPLOY_DIR/.env" | cut -d'=' -f2- | tr -d '"'\'' ' || echo '')"
  if [[ "$base" == *"172.24.0.1:32125"* || "$base" == *"ai-gateway"* ]]; then
    echo "G"
  elif [[ "$provider" == "gemini" ]]; then
    # legado: config gemini-direto não existe mais; "?" força failover ao Tier 0
    echo "?"
  elif [[ "$base" == *"api.groq.com"* ]]; then
    echo "D"
  elif [[ "$base" == *"openrouter.ai"* ]]; then
    echo "E"
  elif [[ "$base" == *"ollama.com"* ]]; then
    echo "B"
  else
    echo "A"
  fi
}

get_profile_name() {
  case "$1" in
    A) echo "Tier 4: Ollama Local (lfm2.5:8b @ 203.0.113.100)" ;;
    B) echo "Tier 3: Ollama Cloud ($CLOUD_MODEL @ ollama.com)" ;;
    G) echo "Tier 0: AI Gateway ($GATEWAY_MODEL @ ai-bridge)" ;;
    D) echo "Tier 1: Groq ($GROQ_MODEL @ api.groq.com)" ;;
    E) echo "Tier 2: OpenRouter Free ($OPENROUTER_MODEL @ openrouter.ai)" ;;
    *) echo "Desconhecido ($1)" ;;
  esac
}

# OpenAI-compatible probe: args KEY MODEL BASE_URL TIMEOUT
# rc: 0=ok, 2=429/quota, 1=other error. Error reason goes to stderr (captured by cron log).
# Uses curl, not urllib: Groq's Cloudflare (error 1010) blocks Python-urllib requests.
probe_openai_compat() {
  local key="$1" model="$2" base_url="$3" timeout="${4:-25}"
  if [[ -z "$key" ]]; then
    return 1
  fi
  local url body_file resp code reason
  url="${base_url%/}/chat/completions"
  body_file="$(mktemp)"
  resp="$(mktemp)"
  python3 - "$model" > "$body_file" <<'PY'
import json, sys
print(json.dumps({
    "model": sys.argv[1],
    "messages": [{"role": "user", "content": "PING"}],
    "max_tokens": 5,
}))
PY
  local -a extra=()
  if [[ "$base_url" == *"openrouter.ai"* ]]; then
    extra=(-H "HTTP-Referer: https://aimemory.example.com" -H "X-Title: ai-memory-watchdog")
  fi
  code="$(printf 'Authorization: Bearer %s' "$key" | curl -s --max-time "$timeout" -o "$resp" -w '%{http_code}' \
    -H @- -H "Content-Type: application/json" \
    ${extra[@]+"${extra[@]}"} \
    --data-binary @"$body_file" "$url" || true)"
  rm -f "$body_file"
  if [[ "$code" == "200" ]]; then
    rm -f "$resp"
    return 0
  fi
  reason="$(head -c 200 "$resp" 2>/dev/null)"
  rm -f "$resp"
  echo "probe $model: HTTP ${code:-000}: $reason" >&2
  if [[ "$code" == "429" ]]; then
    return 2
  fi
  return 1
}

probe_tier0_gateway() {
  if [[ -z "$GATEWAY_KEY" ]]; then
    echo "probe gateway: sem GATEWAY_API_KEY no .env" >&2
    return 1
  fi
  probe_openai_compat "$GATEWAY_KEY" "$GATEWAY_MODEL" "$GATEWAY_BASE" 25
}

probe_tier2_groq() {
  # NOTE: reads ONLY GROQ_API_KEY. Never AI_MEMORY_LLM_API_KEY (that holds the
  # *active* provider's key and caused the old Tier-4 permanent-failure bug).
  local key
  key="$(grep -E '^GROQ_API_KEY=' "$DEPLOY_DIR/.env" | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || echo '')"
  probe_openai_compat "$key" "$GROQ_MODEL" "https://api.groq.com/openai/v1" 25
}

probe_tier3_openrouter() {
  local key
  key="$(grep -E '^OPENROUTER_API_KEY=' "$DEPLOY_DIR/.env" | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || echo '')"
  probe_openai_compat "$key" "$OPENROUTER_MODEL" "https://openrouter.ai/api/v1" 25
}

probe_tier4_cloud() {
  # NOTE: reads ONLY OLLAMA_CLOUD_API_KEY (fix: the old probe also matched
  # AI_MEMORY_LLM_API_KEY and head -n1 always picked the active provider's key
  # instead, making this tier permanently fail outside profile B).
  local key
  key="$(grep -E '^OLLAMA_CLOUD_API_KEY=' "$DEPLOY_DIR/.env" | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || echo '')"
  if [[ -z "$key" || "$key" == "ollama-local" ]]; then
    echo "probe ollama-cloud: sem OLLAMA_CLOUD_API_KEY valida no .env" >&2
    return 1
  fi
  probe_openai_compat "$key" "$CLOUD_MODEL" "https://ollama.com/v1" 25
}

probe_tier5_local() {
  probe_openai_compat "ollama-local" "$OLLAMA_LOCAL_MODEL" "$OLLAMA_LOCAL_URL" 60
}

read_state() {
  python3 - "$STATE_FILE" <<'PY'
import json, sys, os
p = sys.argv[1]
if os.path.exists(p):
    try:
        print(open(p).read())
        sys.exit(0)
    except Exception:
        pass
print(json.dumps({
    "gemini_blocked_until": "",
    "groq_blocked_until_utc": "",
    "openrouter_blocked_until_utc": "",
    "active_profile": "unknown",
}))
PY
}

# write_state GEMINI_BLOCKED GROQ_BLOCKED OR_BLOCKED PROFILE REASON
# Empty value clears the corresponding block. Preserves unknown fields.
write_state() {
  python3 - "$STATE_FILE" "$1" "$2" "$3" "$4" "$5" <<'PY'
import json, sys, time, os
p = sys.argv[1]
data = {}
if os.path.exists(p):
    try:
        data = json.load(open(p))
    except Exception:
        data = {}
# migrate legacy field name
if "gemini_blocked_until_utc" in data and "gemini_blocked_until" not in data:
    data["gemini_blocked_until"] = data.pop("gemini_blocked_until_utc")
data["gemini_blocked_until"] = sys.argv[2]
data["groq_blocked_until_utc"] = sys.argv[3]
data["openrouter_blocked_until_utc"] = sys.argv[4]
data["active_profile"] = sys.argv[5]
data["last_switch_reason"] = sys.argv[6]
data["updated_at"] = time.strftime("%Y-%m-%d %H:%M:%S UTC", time.gmtime())
with open(p, "w") as f:
    json.dump(data, f, indent=2)
PY
}

do_switch() {
  local target="$1"
  local reason="$2"
  local gemini_blocked="$3"
  local groq_blocked="$4"
  local or_blocked="$5"
  local old_profile
  old_profile="$(get_active_profile)"

  log "ACTION: Switching profile from $old_profile to $target (Reason: $reason)"
  cd "$DEPLOY_DIR"
  case "$target" in
    G) ./switch-llm.sh g --force ;;
    D) ./switch-llm.sh d --force ;;
    E) ./switch-llm.sh e --force ;;
    B) ./switch-llm.sh b --force ;;
    A) OLLAMA_LOCAL_MODEL="lfm2.5:8b" ./switch-llm.sh a --force ;;
    *) log "ERROR: perfil alvo desconhecido: $target"; return 1 ;;
  esac
  write_state "$gemini_blocked" "$groq_blocked" "$or_blocked" "$target" "$reason"
  log "SUCCESS: Active profile is now $target"

  # Enviar notificacao no Telegram
  local old_desc new_desc
  old_desc="$(get_profile_name "$old_profile")"
  new_desc="$(get_profile_name "$target")"
  notify_telegram "ai-memory: Provedor Alterado ($old_profile -> $target)" "🔄 Troca automatica de provedor LLM

• De: $old_desc
• Para: $new_desc
• Motivo: $reason
• Data/Hora: $(date '+%Y-%m-%d %H:%M:%S %Z')"
}

run_check() {
  local active_profile state_json
  local today_utc
  today_utc="$(date -u +%Y-%m-%d)"
  active_profile="$(get_active_profile)"
  state_json="$(read_state)"

  local groq_blocked or_blocked
  groq_blocked="$(python3 -c "import json; print(json.loads('''$state_json''').get('groq_blocked_until_utc',''))")"
  or_blocked="$(python3 -c "import json; print(json.loads('''$state_json''').get('openrouter_blocked_until_utc',''))")"

  # Reset daily blocks on UTC rollover
  if [[ -n "$groq_blocked" && "$groq_blocked" != "$today_utc" ]]; then
    log "INFO: Novo dia UTC ($today_utc). Limpando bloqueio do Groq ($groq_blocked)."
    groq_blocked=""
  fi
  if [[ -n "$or_blocked" && "$or_blocked" != "$today_utc" ]]; then
    log "INFO: Novo dia UTC ($today_utc). Limpando bloqueio do OpenRouter ($or_blocked)."
    or_blocked=""
  fi

  local target_profile=""
  local switch_reason=""

  # Tier 0: AI Gateway (ai-bridge) — assinaturas, custo marginal zero
  if [[ -z "$GATEWAY_KEY" ]]; then
    log "INFO: Tier 0 (AI Gateway) sem GATEWAY_API_KEY no .env — tier desabilitado."
  else
    set +e
    probe_tier0_gateway
    local gw_rc=$?
    set -e
    if [[ $gw_rc -eq 0 ]]; then
      target_profile="G"
      switch_reason="Tier 0 (AI Gateway) disponivel e saudavel"
    else
      log "WARNING: AI Gateway falhou (rc=$gw_rc). Verificando fallbacks."
    fi
  fi

  # Tier 2: Groq
  if [[ -z "$target_profile" ]]; then
    local groq_key
    groq_key="$(grep -E '^GROQ_API_KEY=' "$DEPLOY_DIR/.env" | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || true)"
    if [[ -z "$groq_key" ]]; then
      log "INFO: Tier 1 (Groq) sem GROQ_API_KEY no .env — tier desabilitado."
    elif [[ -n "$groq_blocked" ]]; then
      log "INFO: Tier 1 (Groq) bloqueado por cota ate $groq_blocked."
    else
      set +e
      probe_tier2_groq
      local groq_rc=$?
      set -e
      if [[ $groq_rc -eq 0 ]]; then
        target_profile="D"
        switch_reason="Tier 1 (Groq) ativo (AI Gateway indisponivel)"
      elif [[ $groq_rc -eq 2 ]]; then
        log "WARNING: Groq 429/cota. Bloqueando ate o fim do dia UTC ($today_utc)."
        groq_blocked="$today_utc"
      else
        log "WARNING: Groq falhou (rc=$groq_rc). Testando Tier 2 (OpenRouter Free)."
      fi
    fi
  fi

  # Tier 3: OpenRouter Free (skipped while key is empty)
  if [[ -z "$target_profile" ]]; then
    local or_key
    or_key="$(grep -E '^OPENROUTER_API_KEY=' "$DEPLOY_DIR/.env" | head -n1 | cut -d'=' -f2- | tr -d '"'\'' ' || true)"
    if [[ -z "$or_key" ]]; then
      log "INFO: Tier 3 (OpenRouter) sem OPENROUTER_API_KEY no .env — tier desabilitado."
    elif [[ -n "$or_blocked" ]]; then
      log "INFO: Tier 3 (OpenRouter) bloqueado por cota ate $or_blocked."
    else
      set +e
      probe_tier3_openrouter
      local or_rc=$?
      set -e
      if [[ $or_rc -eq 0 ]]; then
        target_profile="E"
        switch_reason="Tier 2 (OpenRouter Free) ativo (gateway e Groq indisponiveis)"
      elif [[ $or_rc -eq 2 ]]; then
        log "WARNING: OpenRouter 429/cota. Bloqueando ate o fim do dia UTC ($today_utc)."
        or_blocked="$today_utc"
      else
        log "WARNING: OpenRouter falhou (rc=$or_rc). Testando Tier 3 (Ollama Cloud)."
      fi
    fi
  fi

  # Tier 4: Ollama Cloud
  if [[ -z "$target_profile" ]]; then
    set +e
    probe_tier4_cloud
    local cloud_rc=$?
    set -e
    if [[ $cloud_rc -eq 0 ]]; then
      target_profile="B"
      switch_reason="Tier 3 (Ollama Cloud) ativo (tiers 0-2 indisponiveis)"
    else
      log "WARNING: Ollama Cloud probe falhou (rc=$cloud_rc). Testando Tier 4 (Ollama Local)."
    fi
  fi

  # Tier 5: Ollama Local (last resort)
  if [[ -z "$target_profile" ]]; then
    set +e
    probe_tier5_local
    local local_rc=$?
    set -e
    if [[ $local_rc -eq 0 ]]; then
      target_profile="A"
      switch_reason="Tier 4 (Ollama Local) ativo (todos os cloud indisponiveis)"
    else
      log "ERROR: Todos os tiers falharam nas verificacoes! Mantendo perfil atual $active_profile."
      notify_telegram "ai-memory: ALERTA CRITICO" "⚠️ Todos os provedores LLM (AI Gateway, Groq, OpenRouter, Ollama Cloud, Ollama Local) falharam nas verificacoes de saude!"
      target_profile="$active_profile"
      switch_reason="Todos os provedores falharam"
    fi
  fi

  # Execute switch only if profile differs
  if [[ "$active_profile" != "$target_profile" ]]; then
    do_switch "$target_profile" "$switch_reason" "" "$groq_blocked" "$or_blocked"
  else
    write_state "" "$groq_blocked" "$or_blocked" "$active_profile" "Healthy check"
  fi
}

cmd_status() {
  local active_profile state_json
  local today_utc
  today_utc="$(date -u +%Y-%m-%d)"
  active_profile="$(get_active_profile)"
  state_json="$(read_state)"
  local groq_blocked or_blocked
  groq_blocked="$(python3 -c "import json; print(json.loads('''$state_json''').get('groq_blocked_until_utc',''))")"
  or_blocked="$(python3 -c "import json; print(json.loads('''$state_json''').get('openrouter_blocked_until_utc',''))")"

  echo "========================================================="
  echo " ai-memory Tiered Watchdog Status (Gemini direto removido)"
  echo "========================================================="
  echo " Current Time (UTC): $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  echo " Active Profile:     $active_profile ($(get_profile_name "$active_profile"))"
  echo " Groq Blocked:       ${groq_blocked:-"-"} $([[ "$groq_blocked" == "$today_utc" ]] && echo "(ativo — libera as 00:00 UTC)")"
  echo " OpenRouter Blocked: ${or_blocked:-"-"} $([[ "$or_blocked" == "$today_utc" ]] && echo "(ativo — libera as 00:00 UTC)")"
  echo "---------------------------------------------------------"
  echo " Live Tier Health Probing:"

  set +e
  local rc
  probe_tier0_gateway; rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  [Tier 0] AI Gateway:       ✅ ONLINE ($GATEWAY_MODEL)"
  else
    echo "  [Tier 0] AI Gateway:       ❌ ERROR (rc=$rc)"
  fi

  probe_tier2_groq; rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  [Tier 1] Groq:             ✅ ONLINE ($GROQ_MODEL)"
  else
    echo "  [Tier 1] Groq:             ❌ ERROR (rc=$rc)"
  fi

  probe_tier3_openrouter; rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  [Tier 2] OpenRouter Free:  ✅ ONLINE ($OPENROUTER_MODEL)"
  else
    echo "  [Tier 2] OpenRouter Free:  ❌ ERROR (rc=$rc — sem chave valida, tier pulado)"
  fi

  probe_tier4_cloud; rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  [Tier 3] Ollama Cloud:     ✅ ONLINE ($CLOUD_MODEL)"
  else
    echo "  [Tier 3] Ollama Cloud:     ❌ ERROR (rc=$rc)"
  fi

  probe_tier5_local; rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "  [Tier 4] Ollama Local:     ✅ ONLINE ($OLLAMA_LOCAL_MODEL @ 203.0.113.100)"
  else
    echo "  [Tier 4] Ollama Local:     ❌ ERROR (rc=$rc)"
  fi
  echo "========================================================="
}

case "${1:-check}" in
  status|s)
    cmd_status
    ;;
  check|run|c)
    run_check
    ;;
  *)
    echo "Usage: $0 [status|check]"
    exit 1
    ;;
esac
