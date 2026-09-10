#!/usr/bin/env bash
# switch-llm.sh — A/B/C/D/E LLM provider for ai-memory (homelab)
#
#   A / local      = Ollama local      (default llama3.2:3b @ http://203.0.113.100:11434/v1)
#   B / cloud      = Ollama Cloud      (default gemma4:31b  @ https://ollama.com/v1)
#   C / google     = Google Gemini     (default gemini-2.5-flash free tier)
#   D / groq       = Groq free tier    (default qwen/qwen3.8-27b @ https://api.groq.com/openai/v1)
#   E / openrouter = OpenRouter free   (default google/gemma-4-31b-it:free @ https://openrouter.ai/api/v1)
#
# Usage:
#   ./switch-llm.sh status
#   ./switch-llm.sh probe-gemini
#   ./switch-llm.sh a                 # Ollama local
#   ./switch-llm.sh b                 # Ollama Cloud
#   ./switch-llm.sh c                 # Gemini (aborts on 429 unless --force)
#   ./switch-llm.sh d                 # Groq
#   ./switch-llm.sh e                 # OpenRouter free
#   ./switch-llm.sh wait-c            # poll Google until free, then switch to C
#   ./switch-llm.sh wait-c --interval 300 --timeout 0
#
# Env overrides:
#   OLLAMA_LOCAL_MODEL=llama3.2:3b
#   OLLAMA_LOCAL_BASE=http://203.0.113.100:11434/v1
#   OLLAMA_CLOUD_MODEL=gemma4:31b
#   OLLAMA_CLOUD_BASE=https://ollama.com/v1
#   GEMINI_MODEL=gemini-2.5-flash
#   GEMINI_PROBE_MODEL=gemini-2.5-flash
#   GROQ_MODEL=qwen/qwen3.8-27b
#   OPENROUTER_MODEL=google/gemma-4-31b-it:free
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

ENV_FILE="${ENV_FILE:-$ROOT/.env}"
COMPOSE="${COMPOSE:-docker compose}"

OLLAMA_LOCAL_MODEL="${OLLAMA_LOCAL_MODEL:-llama3.2:3b}"
OLLAMA_LOCAL_BASE="${OLLAMA_LOCAL_BASE:-http://203.0.113.100:11434/v1}"
OLLAMA_CLOUD_MODEL="${OLLAMA_CLOUD_MODEL:-gemma4:31b}"
OLLAMA_CLOUD_BASE="${OLLAMA_CLOUD_BASE:-https://ollama.com/v1}"
GEMINI_MODEL="${GEMINI_MODEL:-gemini-2.5-flash}"
GEMINI_PROBE_MODEL="${GEMINI_PROBE_MODEL:-gemini-2.5-flash}"
GROQ_MODEL="${GROQ_MODEL:-qwen/qwen3.8-27b}"
GROQ_BASE="${GROQ_BASE:-https://api.groq.com/openai/v1}"
OPENROUTER_MODEL="${OPENROUTER_MODEL:-google/gemma-4-31b-it:free}"
OPENROUTER_BASE="${OPENROUTER_BASE:-https://openrouter.ai/api/v1}"
EMBED_BASE="${EMBED_BASE:-http://203.0.113.100:11434/v1}"
EMBED_MODEL="${EMBED_MODEL:-mxbai-embed-large:latest}"
EMBED_DIM="${EMBED_DIM:-1024}"

redact() { sed -E 's/(KEY|TOKEN|SECRET|PASSWORD)=.*/\1=***/I'; }

die() { echo "error: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

env_get() {
  local key="$1"
  python3 - "$ENV_FILE" "$key" <<'PY'
import sys
from pathlib import Path
p, key = Path(sys.argv[1]), sys.argv[2]
if not p.exists():
    raise SystemExit(0)
for line in p.read_text().splitlines():
    line = line.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    if k == key:
        print(v)
        break
PY
}

write_env() {
  export PROFILE
  export OLLAMA_LOCAL_MODEL OLLAMA_LOCAL_BASE
  export OLLAMA_CLOUD_MODEL OLLAMA_CLOUD_BASE
  export GEMINI_MODEL EMBED_BASE EMBED_MODEL EMBED_DIM
  export GROQ_MODEL GROQ_BASE OPENROUTER_MODEL OPENROUTER_BASE
  python3 - "$ENV_FILE" <<'PY'
import os, sys, time
from pathlib import Path

env_path = Path(sys.argv[1])
old = {}
if env_path.exists():
    for line in env_path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        old[k] = v

profile = os.environ["PROFILE"]  # local | cloud | gemini
auth = old.get("AI_MEMORY_AUTH_TOKEN") or os.environ.get("AI_MEMORY_AUTH_TOKEN")
if not auth:
    raise SystemExit("AI_MEMORY_AUTH_TOKEN missing in .env")

allowed = old.get(
    "AI_MEMORY_ALLOWED_HOSTS",
    "homeserver,homeserver,203.0.113.100,localhost,127.0.0.1,aimemory.example.com",
)

ollama_cloud_key = (
    old.get("AI_MEMORY_LLM_API_KEY")
    or old.get("LLM_API_KEY")
    or os.environ.get("OLLAMA_CLOUD_API_KEY")
    or ""
)
# Prefer a dedicated cloud key if we previously stashed it
if old.get("OLLAMA_CLOUD_API_KEY"):
    ollama_cloud_key = old["OLLAMA_CLOUD_API_KEY"]

gemini_key = (
    old.get("GEMINI_API_KEY")
    or old.get("GOOGLE_API_KEY")
    or os.environ.get("GEMINI_API_KEY")
    or os.environ.get("GOOGLE_API_KEY")
    or ""
)

groq_key = old.get("GROQ_API_KEY") or os.environ.get("GROQ_API_KEY") or ""
openrouter_key = old.get("OPENROUTER_API_KEY") or os.environ.get("OPENROUTER_API_KEY") or ""

local_key = old.get("OLLAMA_LOCAL_API_KEY") or "ollama-local"

vals = {
    "AI_MEMORY_DATA_DIR": old.get("AI_MEMORY_DATA_DIR", "/data"),
    "AI_MEMORY_AUTH_TOKEN": auth,
    "AI_MEMORY_ALLOWED_HOSTS": allowed,
    "AI_MEMORY_EMBEDDING_PROVIDER": "openai",
    "AI_MEMORY_EMBEDDING_BASE_URL": os.environ.get("EMBED_BASE", "http://203.0.113.100:11434/v1"),
    "AI_MEMORY_EMBEDDING_MODEL": os.environ.get("EMBED_MODEL", "mxbai-embed-large:latest"),
    "AI_MEMORY_EMBEDDING_DIM": os.environ.get("EMBED_DIM", "1024"),
    "OPENAI_API_KEY": old.get("OPENAI_API_KEY") or "ollama-local",
    "AI_MEMORY_LLM_COMPAT_STRICT": "false",
    "OLLAMA_LOCAL_API_KEY": local_key,
}

# Persist cloud keys for A/B/C/D/E reversibility
if ollama_cloud_key and ollama_cloud_key not in ("ollama", "ollama-local"):
    vals["OLLAMA_CLOUD_API_KEY"] = ollama_cloud_key
if gemini_key:
    vals["GEMINI_API_KEY"] = gemini_key
    vals["GOOGLE_API_KEY"] = gemini_key
if groq_key:
    vals["GROQ_API_KEY"] = groq_key
    vals["GROQ_MODEL"] = os.environ.get("GROQ_MODEL", "qwen/qwen3.8-27b")
if openrouter_key:
    vals["OPENROUTER_API_KEY"] = openrouter_key
    vals["OPENROUTER_MODEL"] = os.environ.get("OPENROUTER_MODEL", "google/gemma-4-31b-it:free")

if profile == "local":
    vals["AI_MEMORY_LLM_PROVIDER"] = "openai-compat"
    vals["AI_MEMORY_LLM_MODEL"] = os.environ.get("OLLAMA_LOCAL_MODEL", "llama3.2:3b")
    vals["AI_MEMORY_LLM_BASE_URL"] = os.environ.get("OLLAMA_LOCAL_BASE", "http://203.0.113.100:11434/v1")
    vals["AI_MEMORY_LLM_API_KEY"] = local_key
    vals["LLM_API_KEY"] = local_key
    # OPENAI_API_KEY also used by some paths for openai-compat
    vals["OPENAI_API_KEY"] = local_key
elif profile == "cloud":
    if not ollama_cloud_key or ollama_cloud_key in ("ollama", "ollama-local"):
        raise SystemExit(
            "missing Ollama Cloud API key "
            "(OLLAMA_CLOUD_API_KEY or AI_MEMORY_LLM_API_KEY from cloud profile)"
        )
    vals["AI_MEMORY_LLM_PROVIDER"] = "openai-compat"
    vals["AI_MEMORY_LLM_MODEL"] = os.environ.get("OLLAMA_CLOUD_MODEL", "gemma4:31b")
    vals["AI_MEMORY_LLM_BASE_URL"] = os.environ.get("OLLAMA_CLOUD_BASE", "https://ollama.com/v1")
    vals["AI_MEMORY_LLM_API_KEY"] = ollama_cloud_key
    vals["LLM_API_KEY"] = ollama_cloud_key
    vals["OLLAMA_CLOUD_API_KEY"] = ollama_cloud_key
elif profile == "gemini":
    if not gemini_key:
        raise SystemExit("missing GEMINI_API_KEY / GOOGLE_API_KEY in .env")
    vals["AI_MEMORY_LLM_PROVIDER"] = "gemini"
    vals["AI_MEMORY_LLM_MODEL"] = os.environ.get("GEMINI_MODEL", "gemini-2.5-flash")
    vals["GEMINI_API_KEY"] = gemini_key
    vals["GOOGLE_API_KEY"] = gemini_key
    # Live LLM key must be the Gemini key; the Ollama Cloud key stays persisted
    # as OLLAMA_CLOUD_API_KEY (written above) for quick A/B restore.
    vals["AI_MEMORY_LLM_API_KEY"] = gemini_key
    vals["LLM_API_KEY"] = gemini_key
    # Do NOT set AI_MEMORY_LLM_BASE_URL here: the gemini provider appends
    # /v1beta/models/... to it, so an OpenAI-compat base (e.g. ollama.com/v1)
    # produces /v1/v1beta/... and 404s. Absent = Google's default endpoint.
elif profile == "groq":
    if not groq_key:
        raise SystemExit(
            "missing GROQ_API_KEY in .env (free key at https://console.groq.com/keys)"
        )
    vals["AI_MEMORY_LLM_PROVIDER"] = "openai-compat"
    vals["AI_MEMORY_LLM_MODEL"] = os.environ.get("GROQ_MODEL", "qwen/qwen3.8-27b")
    vals["AI_MEMORY_LLM_BASE_URL"] = os.environ.get("GROQ_BASE", "https://api.groq.com/openai/v1")
    vals["AI_MEMORY_LLM_API_KEY"] = groq_key
    vals["LLM_API_KEY"] = groq_key
    vals["GROQ_API_KEY"] = groq_key
elif profile == "openrouter":
    if not openrouter_key:
        raise SystemExit(
            "missing OPENROUTER_API_KEY in .env (free key at https://openrouter.ai/keys)"
        )
    vals["AI_MEMORY_LLM_PROVIDER"] = "openai-compat"
    vals["AI_MEMORY_LLM_MODEL"] = os.environ.get("OPENROUTER_MODEL", "google/gemma-4-31b-it:free")
    vals["AI_MEMORY_LLM_BASE_URL"] = os.environ.get("OPENROUTER_BASE", "https://openrouter.ai/api/v1")
    vals["AI_MEMORY_LLM_API_KEY"] = openrouter_key
    vals["LLM_API_KEY"] = openrouter_key
    vals["OPENROUTER_API_KEY"] = openrouter_key
else:
    raise SystemExit(f"unknown profile {profile}")

ts = time.strftime("%Y%m%d%H%M%S")
if env_path.exists():
    bak = env_path.with_name(f".env.bak.switch-{profile}-{ts}")
    bak.write_text(env_path.read_text())
    print(f"backup={bak.name}")

order = [
    "AI_MEMORY_DATA_DIR",
    "AI_MEMORY_AUTH_TOKEN",
    "AI_MEMORY_ALLOWED_HOSTS",
    "AI_MEMORY_LLM_PROVIDER",
    "AI_MEMORY_LLM_MODEL",
    "AI_MEMORY_LLM_BASE_URL",
    "AI_MEMORY_LLM_API_KEY",
    "AI_MEMORY_LLM_COMPAT_STRICT",
    "LLM_API_KEY",
    "GROQ_API_KEY",
    "GROQ_MODEL",
    "OPENROUTER_API_KEY",
    "OPENROUTER_MODEL",
    "OLLAMA_CLOUD_API_KEY",
    "OLLAMA_LOCAL_API_KEY",
    "GEMINI_API_KEY",
    "GOOGLE_API_KEY",
    "AI_MEMORY_EMBEDDING_PROVIDER",
    "AI_MEMORY_EMBEDDING_BASE_URL",
    "AI_MEMORY_EMBEDDING_MODEL",
    "AI_MEMORY_EMBEDDING_DIM",
    "OPENAI_API_KEY",
]
lines = []
seen = set()
for k in order:
    if k in vals:
        lines.append(f"{k}={vals[k]}")
        seen.add(k)
for k, v in sorted(vals.items()):
    if k not in seen:
        lines.append(f"{k}={v}")
env_path.write_text("\n".join(lines) + "\n")
print(f"wrote {env_path} profile={profile}")
for line in lines:
    k = line.split("=", 1)[0]
    if any(x in k for x in ("KEY", "TOKEN", "SECRET", "PASSWORD")):
        print(f"  {k}=***")
    else:
        print(f"  {line}")
PY
}

recreate() {
  need docker
  $COMPOSE up -d --force-recreate
  local i st
  for _ in $(seq 1 20); do
    st="$(docker inspect ai-memory --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' 2>/dev/null || echo missing)"
    echo "health=$st"
    if [[ "$st" == "healthy" || "$st" == "running" ]]; then
      break
    fi
    sleep 2
  done
}

smoke() {
  local provider model
  provider="$(env_get AI_MEMORY_LLM_PROVIDER)"
  model="$(env_get AI_MEMORY_LLM_MODEL)"
  echo "smoke provider=$provider model=$model"
  if [[ "$provider" == "gemini" ]]; then
    docker exec ai-memory sh -c \
      "ai-memory llm-test --provider gemini --model \"$model\" --api-key \"\$GEMINI_API_KEY\" --prompt 'Reply ONLY with JSON: {\"ok\":true,\"via\":\"gemini\"}'"
  else
    docker exec ai-memory sh -c \
      "ai-memory llm-test --provider openai-compat --model \"\$AI_MEMORY_LLM_MODEL\" --base-url \"\$AI_MEMORY_LLM_BASE_URL\" --api-key \"\$AI_MEMORY_LLM_API_KEY\" --prompt 'Reply ONLY with JSON: {\"ok\":true,\"via\":\"openai-compat\"}'"
  fi
}

probe_gemini() {
  # exit 0 if OK, 2 if 429/cap, 1 other error
  need python3
  local key model
  key="$(env_get GEMINI_API_KEY)"
  if [[ -z "$key" ]]; then
    key="$(env_get GOOGLE_API_KEY)"
  fi
  [[ -n "$key" ]] || die "no GEMINI_API_KEY/GOOGLE_API_KEY in $ENV_FILE"
  model="${GEMINI_PROBE_MODEL}"
  python3 - "$key" "$model" <<'PY'
import json, sys, urllib.request, urllib.error
key, model = sys.argv[1], sys.argv[2]
url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={key}"
body = json.dumps({"contents":[{"parts":[{"text":"Reply with exactly: PONG"}]}]}).encode()
req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json"}, method="POST")
try:
    with urllib.request.urlopen(req, timeout=30) as r:
        d = json.loads(r.read().decode())
    text = (((d.get("candidates") or [{}])[0].get("content") or {}).get("parts") or [{}])[0].get("text", "")
    print(f"gemini_probe OK model={model} text={text!r}"[:160])
    sys.exit(0)
except urllib.error.HTTPError as e:
    err = e.read().decode(errors="replace")
    try:
        msg = json.loads(err).get("error", {}).get("message", err)
    except Exception:
        msg = err
    print(f"gemini_probe HTTP {e.code}: {msg[:200]}")
    low = msg.lower()
    if e.code == 429 or "spend cap" in low or "resource_exhausted" in low or "quota" in low:
        sys.exit(2)
    sys.exit(1)
except Exception as e:
    print(f"gemini_probe ERR: {e}")
    sys.exit(1)
PY
}

probe_local() {
  need python3
  local base model
  base="${OLLAMA_LOCAL_BASE%/}"
  model="${OLLAMA_LOCAL_MODEL}"
  python3 - "$base" "$model" <<'PY'
import json, sys, urllib.request, urllib.error
base, model = sys.argv[1], sys.argv[2]
url = f"{base}/chat/completions"
body = json.dumps({
    "model": model,
    "messages": [{"role": "user", "content": "Reply with exactly: PONG"}],
    "max_tokens": 8,
    "temperature": 0,
}).encode()
req = urllib.request.Request(
    url, data=body,
    headers={"Content-Type": "application/json", "Authorization": "Bearer ollama"},
    method="POST",
)
try:
    with urllib.request.urlopen(req, timeout=90) as r:
        d = json.loads(r.read().decode())
    text = ((d.get("choices") or [{}])[0].get("message") or {}).get("content", "")
    print(f"local_probe OK model={model} text={text!r}"[:160])
    sys.exit(0)
except Exception as e:
    print(f"local_probe ERR: {e}")
    sys.exit(1)
PY
}

probe_groq() {
  # exit 0 if OK, 2 if 429/quota, 1 other error
  need python3
  local key
  key="$(env_get GROQ_API_KEY)"
  [[ -n "$key" ]] || die "no GROQ_API_KEY in $ENV_FILE"
  python3 - "$key" "$GROQ_MODEL" "$GROQ_BASE" <<'PY'
import json, sys, urllib.request, urllib.error
key, model, base = sys.argv[1], sys.argv[2], sys.argv[3]
url = base.rstrip("/") + "/chat/completions"
body = json.dumps({
    "model": model,
    "messages": [{"role": "user", "content": "Reply with exactly: PONG"}],
    "max_tokens": 8,
    "temperature": 0,
}).encode()
req = urllib.request.Request(url, data=body, headers={
    "Content-Type": "application/json", "Authorization": f"Bearer {key}",
}, method="POST")
try:
    with urllib.request.urlopen(req, timeout=30) as r:
        d = json.loads(r.read().decode())
    text = ((d.get("choices") or [{}])[0].get("message") or {}).get("content", "")
    print(f"groq_probe OK model={model} text={text!r}"[:160])
    sys.exit(0)
except urllib.error.HTTPError as e:
    err = e.read().decode(errors="replace")
    print(f"groq_probe HTTP {e.code}: {err[:200]}")
    sys.exit(2 if e.code == 429 else 1)
except Exception as e:
    print(f"groq_probe ERR: {e}")
    sys.exit(1)
PY
}

probe_openrouter() {
  # exit 0 if OK, 2 if 429/quota, 1 other error
  need python3
  local key
  key="$(env_get OPENROUTER_API_KEY)"
  [[ -n "$key" ]] || die "no OPENROUTER_API_KEY in $ENV_FILE"
  python3 - "$key" "$OPENROUTER_MODEL" "$OPENROUTER_BASE" <<'PY'
import json, sys, urllib.request, urllib.error
key, model, base = sys.argv[1], sys.argv[2], sys.argv[3]
url = base.rstrip("/") + "/chat/completions"
body = json.dumps({
    "model": model,
    "messages": [{"role": "user", "content": "Reply with exactly: PONG"}],
    "max_tokens": 8,
    "temperature": 0,
}).encode()
req = urllib.request.Request(url, data=body, headers={
    "Content-Type": "application/json",
    "Authorization": f"Bearer {key}",
    "HTTP-Referer": "https://aimemory.example.com",
    "X-Title": "ai-memory-watchdog",
}, method="POST")
try:
    with urllib.request.urlopen(req, timeout=30) as r:
        d = json.loads(r.read().decode())
    text = ((d.get("choices") or [{}])[0].get("message") or {}).get("content", "")
    print(f"openrouter_probe OK model={model} text={text!r}"[:160])
    sys.exit(0)
except urllib.error.HTTPError as e:
    err = e.read().decode(errors="replace")
    print(f"openrouter_probe HTTP {e.code}: {err[:200]}")
    sys.exit(2 if e.code == 429 else 1)
except Exception as e:
    print(f"openrouter_probe ERR: {e}")
    sys.exit(1)
PY
}

profile_label() {
  case "$1" in
    local) echo "A=ollama-local" ;;
    cloud) echo "B=ollama-cloud" ;;
    gemini) echo "C=google-gemini" ;;
    groq) echo "D=groq-free" ;;
    openrouter) echo "E=openrouter-free" ;;
    *) echo "$1" ;;
  esac
}

cmd_status() {
  local provider base model letter="?"
  provider="$(env_get AI_MEMORY_LLM_PROVIDER)"
  model="$(env_get AI_MEMORY_LLM_MODEL)"
  base="$(env_get AI_MEMORY_LLM_BASE_URL)"
  if [[ "$provider" == "gemini" ]]; then
    letter="C"
  elif [[ "$base" == *"api.groq.com"* ]]; then
    letter="D"
  elif [[ "$base" == *"openrouter.ai"* ]]; then
    letter="E"
  elif [[ "$base" == *"ollama.com"* ]]; then
    letter="B"
  elif [[ "$provider" == "openai-compat" ]]; then
    letter="A"
  fi
  echo "=== active: $letter ($(profile_label "$(
    if [[ $letter == A ]]; then echo local
    elif [[ $letter == B ]]; then echo cloud
    elif [[ $letter == C ]]; then echo gemini
    elif [[ $letter == D ]]; then echo groq
    elif [[ $letter == E ]]; then echo openrouter
    else echo unknown; fi
  )")) ==="
  echo "=== .env LLM (redacted) ==="
  if [[ -f "$ENV_FILE" ]]; then
    grep -E 'AI_MEMORY_LLM_|GEMINI_|GOOGLE_API|OLLAMA_|EMBED' "$ENV_FILE" | redact || true
  else
    echo "(no .env)"
  fi
  echo "=== container ==="
  docker inspect ai-memory --format 'status={{.State.Status}} health={{if .State.Health}}{{.State.Health.Status}}{{else}}n/a{{end}}' 2>/dev/null || echo "container missing"
  docker inspect ai-memory --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
    | grep -E 'AI_MEMORY_LLM_|GEMINI_|GOOGLE_API|OLLAMA_|EMBED' | redact | sort || true
  echo "=== provider status (server) ==="
  if docker exec ai-memory ai-memory status --json >/tmp/aim-status.json 2>/dev/null; then
    python3 - <<'PY'
import json
d = json.load(open("/tmp/aim-status.json"))
print(json.dumps(d.get("providers"), indent=2)[:2000])
PY
  else
    echo "(status unavailable)"
  fi
  echo "=== map ==="
  echo "  A  local       $OLLAMA_LOCAL_MODEL  @ $OLLAMA_LOCAL_BASE"
  echo "  B  cloud       $OLLAMA_CLOUD_MODEL  @ $OLLAMA_CLOUD_BASE"
  echo "  C  google      $GEMINI_MODEL"
  echo "  D  groq        $GROQ_MODEL  @ $GROQ_BASE"
  echo "  E  openrouter  $OPENROUTER_MODEL  @ $OPENROUTER_BASE"
}

cmd_switch() {
  local profile="$1"
  local force="${2:-0}"
  export PROFILE="$profile"
  export OLLAMA_LOCAL_MODEL OLLAMA_LOCAL_BASE
  export OLLAMA_CLOUD_MODEL OLLAMA_CLOUD_BASE
  export GEMINI_MODEL EMBED_BASE EMBED_MODEL EMBED_DIM
  export GROQ_MODEL GROQ_BASE OPENROUTER_MODEL OPENROUTER_BASE

  echo "switching to $(profile_label "$profile")..."

  if [[ "$profile" == "gemini" && "$force" != "1" ]]; then
    echo "probing Gemini before switch..."
    set +e
    probe_gemini
    local rc=$?
    set -e
    if [[ $rc -eq 2 ]]; then
      die "Google still capped/429. Use: $0 wait-c   or   $0 c --force"
    elif [[ $rc -ne 0 ]]; then
      die "Gemini probe failed (rc=$rc). Fix key/network or pass --force"
    fi
  fi

  if [[ "$profile" == "local" && "$force" != "1" ]]; then
    echo "probing Ollama local before switch..."
    set +e
    probe_local
    local lrc=$?
    set -e
    if [[ $lrc -ne 0 ]]; then
      die "Ollama local probe failed. Start/fix Ollama or pass --force (model=$OLLAMA_LOCAL_MODEL)"
    fi
  fi

  if [[ "$profile" == "groq" && "$force" != "1" ]]; then
    echo "probing Groq before switch..."
    set +e
    probe_groq
    local grc=$?
    set -e
    if [[ $grc -ne 0 ]]; then
      die "Groq probe failed (rc=$grc). Fix key/model or pass --force (model=$GROQ_MODEL)"
    fi
  fi

  if [[ "$profile" == "openrouter" && "$force" != "1" ]]; then
    echo "probing OpenRouter before switch..."
    set +e
    probe_openrouter
    local orc=$?
    set -e
    if [[ $orc -ne 0 ]]; then
      die "OpenRouter probe failed (rc=$orc). Fix key/model or pass --force (model=$OPENROUTER_MODEL)"
    fi
  fi

  write_env
  recreate
  echo "=== smoke ==="
  smoke
  echo "OK: switched to $(profile_label "$profile")"
}

cmd_wait_c() {
  local interval="${INTERVAL:-300}"
  local timeout="${TIMEOUT:-0}"  # 0 = forever
  local start now elapsed rc
  start=$(date +%s)
  echo "waiting for Gemini free (model=$GEMINI_PROBE_MODEL interval=${interval}s timeout=${timeout}s)..."
  while true; do
    set +e
    probe_gemini
    rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
      echo "Gemini available — switching to C"
      cmd_switch gemini 0
      return 0
    fi
    if [[ $rc -ne 2 ]]; then
      echo "non-quota error (rc=$rc); will keep polling"
    else
      echo "still capped/429"
    fi
    if [[ "$timeout" != "0" ]]; then
      now=$(date +%s)
      elapsed=$((now - start))
      if (( elapsed >= timeout )); then
        die "timeout waiting for Gemini (${timeout}s)"
      fi
    fi
    sleep "$interval"
  done
}

usage() {
  awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} /^$/{print; next} {exit}' "$0"
}

FORCE=0
INTERVAL=300
TIMEOUT=0
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --interval)
      INTERVAL="$2"
      shift 2
      ;;
    --timeout)
      TIMEOUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      ARGS+=("$1")
      shift
      ;;
  esac
done
set -- "${ARGS[@]:-}"

cmd="${1:-status}"
case "$cmd" in
  status|s) cmd_status ;;
  probe-gemini|probe|p) probe_gemini ;;
  probe-local|pl) probe_local ;;
  probe-groq|pg) probe_groq ;;
  probe-openrouter|po) probe_openrouter ;;
  a|A|local|ollama-local)
    cmd_switch local "$FORCE"
    ;;
  b|B|cloud|ollama-cloud|ollama)
    cmd_switch cloud "$FORCE"
    ;;
  c|C|gemini|google)
    cmd_switch gemini "$FORCE"
    ;;
  d|D|groq)
    cmd_switch groq "$FORCE"
    ;;
  e|E|openrouter|openrouter-free)
    cmd_switch openrouter "$FORCE"
    ;;
  wait-c|wait-gemini|wait|wait-b)
    # wait-b kept as alias for wait-c (old name)
    INTERVAL="$INTERVAL" TIMEOUT="$TIMEOUT" cmd_wait_c
    ;;
  smoke) smoke ;;
  *)
    usage
    die "unknown command: $cmd"
    ;;
esac
