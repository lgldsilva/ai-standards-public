#!/usr/bin/env bash
# resolve.sh — (harness, payload, env) → id canônico de provider (ou nada).
# Requer common.sh (usage_provider_file). Ordem:
#   AI_STATUSLINE_USAGE_PROVIDER (off desliga) → provider do payload →
#   prefixo "provider/model" → host de model.base_url → host de
#   ANTHROPIC_BASE_URL/OPENAI_BASE_URL → default do harness.
# Provider explícito ou host conhecido-ausente => para sem inventar outro.

# alias → id canônico (vazio se desconhecido)
usage_alias() {
  usage_lc "$1"
  case "$USAGE_LC" in
    zai|zai-signed|zai-coding-plan|z-ai|zhipu) echo zai ;;
    kimi|kimi-coding|kimi-for-coding|kimi-code|moonshot-coding) echo kimi ;;
    deepseek) echo deepseek ;;
    openrouter) echo openrouter ;;
    anthropic|claude) echo claude ;;
    openai|openai-codex|codex|chatgpt) echo codex ;;
    github-copilot|copilot) echo copilot ;;
    xai|grok) echo xai ;;
    cursor|cursor-acp) echo cursor ;;
    opencode-go) echo opencode-go ;;
    ollama-cloud) echo ollama-cloud ;;
    deepinfra) echo deepinfra ;;
    neuralwatt) echo neuralwatt ;;
  esac
}

usage_host_of() {
  local h=$1
  h=${h#*://}; h=${h%%/*}; h=${h##*@}; h=${h%%:*}
  usage_lc "$h"; printf '%s' "$USAGE_LC"
}

usage_host_id() {
  case "$1" in
    api.z.ai|open.bigmodel.cn) echo zai ;;
    api.kimi.com|api.moonshot.*) echo kimi ;;
    api.deepseek.com) echo deepseek ;;
    ollama.com) echo ollama-cloud ;;
    api.deepinfra.com) echo deepinfra ;;
    api.neuralwatt.com) echo neuralwatt ;;
    openrouter.ai) echo openrouter ;;
    api.x.ai) echo xai ;;
    api.anthropic.com) echo claude ;;
    chatgpt.com) echo codex ;;
  esac
}

usage_harness_default() {
  case "$1" in
    claude) echo claude ;; grok) echo xai ;; kimi) echo kimi ;;
    copilot) echo copilot ;; cursor) echo cursor ;; codex) echo codex ;;
  esac
}

# usage_resolve <harness> <payload-json> → imprime o id ou nada
usage_resolve() {
  local harness=$1 payload=$2 override prov mid burl auth id="" line pfx host
  override=${AI_STATUSLINE_USAGE_PROVIDER:-}
  if [ "$override" = off ]; then return 0; fi
  if [ -n "$override" ]; then
    id=$(usage_alias "$override"); if [ -z "$id" ]; then usage_lc "$override"; id=$USAGE_LC; fi
    usage_emit "$id"; return 0
  fi

  line=$(printf '%s' "$payload" | jq -r '
    def s: if type == "string" then . else "" end;
    (.model | if type == "object" then . else {} end) as $m
    | [ (($m.provider // .provider // .providerID // "") | s),
        ((if (.model | type) == "object" then .model.id elif (.model | type) == "string" then .model else null end) // "" | s),
        (($m.base_url // $m.baseUrl // "") | s),
        ((.auth // "") | s) ] | join("\u001f")' 2>/dev/null) || line=""
  IFS=$'\x1f' read -r prov mid burl auth <<<"$line"

  if [ -n "$prov" ]; then
    id=$(usage_alias "$prov")
    usage_emit_gated "$id" "$auth"; return 0
  fi
  case "$mid" in
    */*) pfx=${mid%%/*}; id=$(usage_alias "$pfx")
         if [ -n "$id" ]; then usage_emit_gated "$id" "$auth"; return 0; fi ;;
  esac
  if [ -n "$burl" ]; then
    host=$(usage_host_of "$burl"); usage_emit "$(usage_host_id "$host")"; return 0
  fi
  case "$harness" in
    claude|"") if [ -n "${ANTHROPIC_BASE_URL:-}" ]; then
                 host=$(usage_host_of "$ANTHROPIC_BASE_URL"); usage_emit "$(usage_host_id "$host")"; return 0
               fi ;;
  esac
  case "$harness" in
    codex|"") if [ -n "${OPENAI_BASE_URL:-}" ]; then
                host=$(usage_host_of "$OPENAI_BASE_URL"); usage_emit "$(usage_host_id "$host")"; return 0
              fi ;;
  esac
  usage_emit "$(usage_harness_default "$harness")"
}

# codex só vale com OAuth (ou auth ausente); api_key não tem cota de assinatura
usage_emit_gated() {
  if [ "$1" = codex ] && [ "$2" = api_key ]; then return 0; fi
  usage_emit "$1"
}

# só emite se existir providers/<id>.sh
usage_emit() {
  [ -n "$1" ] || return 0
  usage_valid_id "$1" || return 0
  usage_provider_file "$1" sh >/dev/null || return 0
  printf '%s\n' "$1"
}
