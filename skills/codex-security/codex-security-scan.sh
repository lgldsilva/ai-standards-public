#!/usr/bin/env bash
# codex-security-scan.sh — run @openai/codex-security scans billed to one of
# the owner's inference plans. The API key is read from the pi agent's auth store
# (~/.pi/agent/auth.json) and exported only into the scan process environment;
# it is never printed, logged, or written to disk.
#
# Usage:
#   codex-security-scan.sh [profile] [codex-security scan args...]
#
# Profiles:
#   qwen   Qwen token plan (default). Responses API supported.
#   zai    z.ai coding plan. BLOCKED: the endpoint has no Responses API and
#          the bundled Codex runtime no longer accepts wire_api="chat".
#
# Environment:
#   CODEX_SEC_MODEL     model id override (default per profile)
#   CODEX_SEC_EFFORT    reasoning effort override (default: high)
#   CODEX_SEC_ZAI_FORCE set to 1 to attempt the zai profile anyway (in case
#                       z.ai ships a Responses API later)
#   PI_AUTH_JSON        alternate pi auth store path
set -euo pipefail

PI_AUTH_JSON="${PI_AUTH_JSON:-$HOME/.pi/agent/auth.json}"

log() { printf '%s\n' "$*" >&2; }
die() { log "codex-security-scan: $*"; exit 2; }

profile="qwen"
if [ $# -gt 0 ]; then
	case "$1" in
	qwen | zai)
		profile="$1"
		shift
		;;
	-h | --help)
		sed -n '2,22p' "$0"
		exit 0
		;;
	esac
fi

case "$profile" in
qwen)
	pi_field="qwen-token-plan"
	env_var="QWEN_TOKEN_PLAN_API_KEY"
	base_url="https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1"
	wire_api="responses"
	default_model="qwen3.8-max-preview"
	;;
zai)
	if [ "${CODEX_SEC_ZAI_FORCE:-0}" != "1" ]; then
		die "profile 'zai' is blocked: https://api.z.ai/api/coding/paas/v4 has no /responses endpoint (HTTP 404) and the Codex runtime bundled with @openai/codex-security dropped wire_api=\"chat\". Use the 'qwen' profile (e.g. qwen3.8-max-preview) or set CODEX_SEC_ZAI_FORCE=1 to retry anyway."
	fi
	pi_field="zai"
	env_var="ZAI_API_KEY"
	base_url="https://api.z.ai/api/coding/paas/v4"
	wire_api="responses"
	default_model="glm-5.2"
	;;
esac

model="${CODEX_SEC_MODEL:-$default_model}"
effort="${CODEX_SEC_EFFORT:-high}"

[ -r "$PI_AUTH_JSON" ] || die "pi auth store not readable: $PI_AUTH_JSON"

api_key="$(python3 - "$PI_AUTH_JSON" "$pi_field" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
entry = data.get(sys.argv[2]) or {}
key = entry.get("key", "")
if not key:
    sys.exit(f"no API key stored for pi provider {sys.argv[2]!r}")
print(key)
PY
)" || die "could not extract the '$pi_field' key from $PI_AUTH_JSON"

# Do not duplicate flags the caller already passed.
has_flag() {
	local needle="$1"
	shift
	for arg in "$@"; do
		if [ "$arg" = "$needle" ] || [ "${arg#"$needle"=}" != "$arg" ]; then
			return 0
		fi
	done
	return 1
}

args=("$@")
has_flag --model "$@" || args+=(--model "$model")
has_flag --effort "$@" || args+=(--effort "$effort")

args+=(
	--codex "model_provider=\"$profile\""
	--codex "model_providers.$profile={name=\"$profile (pi)\", base_url=\"$base_url\", env_key=\"$env_var\", wire_api=\"$wire_api\"}"
)

log "codex-security: profile=$profile model=$model effort=$effort wire_api=$wire_api (key from pi:$pi_field, redacted)"
env "$env_var=$api_key" npx --yes @openai/codex-security scan "${args[@]}"
