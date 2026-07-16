#!/usr/bin/env bash
# provision-remote.sh — enables ai-standards GitOps on a remote machine.
# Runs FROM the machine that already has Gitea credentials (e.g.: the Mac).
#
# What it does (idempotent):
#   1. creates a READ-ONLY deploy token in Gitea (via git credential fill — does not expose password);
#   2. injects the credential into the remote's credential store (via stdin, outside argv/log);
#   3. converts the remote directory into a GitOps clone (fetch + reset --hard origin/main + clean);
#   4. runs remote bootstrap (global hooks + sync + scheduling).
#
# Usage:  bin/provision-remote.sh <user@host> [schedule]
#   schedule (optional): daily (default) | weekly | hourly | <N>m | <N>h
#
# Pre-requisites on remote: must already have the repo at ~/.config/ai-standards (clone OR rsync copy with .git),
#   resolve gitea.homeserver.lan (/etc/hosts) and trust the Gitea CA (trust store).
set -euo pipefail

REMOTE="${1:?uso: provision-remote.sh <user@host> [schedule]}"
SCHEDULE="${2:-daily}"
HOST="${GITEA_HOST:-gitea.homeserver.lan}"
REPO_PATH="${AIS_REMOTE_PATH:-.config/ai-standards}"
TOKEN_NAME="${AIS_TOKEN_NAME:-ai-standards-deploy-$(echo "$REMOTE" | tr -c 'a-zA-Z0-9' '-')}"

echo "→ obtaining local Gitea credential (git credential fill)"
creds=$(printf 'protocol=https\nhost=%s\n\n' "$HOST" | git credential fill 2>/dev/null)
user=$(printf '%s\n' "$creds" | sed -n 's/^username=//p')
pass=$(printf '%s\n' "$creds" | sed -n 's/^password=//p')
[ -n "$user" ] && [ -n "$pass" ] || { echo "no credential for $HOST on this machine"; exit 1; }

echo "→ creating read-only deploy token '$TOKEN_NAME' (recreates if exists)"
curl -s -u "$user:$pass" -X DELETE "https://$HOST/api/v1/users/$user/tokens/$TOKEN_NAME" >/dev/null 2>&1 || true
resp=$(curl -s -w '\n%{http_code}' -u "$user:$pass" -H 'Content-Type: application/json' \
  -X POST "https://$HOST/api/v1/users/$user/tokens" \
  -d "{\"name\":\"$TOKEN_NAME\",\"scopes\":[\"read:repository\"]}")
code=$(printf '%s' "$resp" | tail -1); body=$(printf '%s' "$resp" | sed '$d')
tok=$(printf '%s' "$body" | { command -v jq >/dev/null && jq -r '.sha1 // empty' || sed -n 's/.*"sha1":"\([^"]*\)".*/\1/p'; })
[ -n "$tok" ] || { echo "failed to create token (HTTP $code): $(printf '%s' "$body" | head -c 200)"; exit 1; }
echo "  ✓ token created (HTTP $code)"

echo "→ setting up GitOps on remote $REMOTE"
printf 'protocol=https\nhost=%s\nusername=%s\npassword=%s\n\n' "$HOST" "$user" "$tok" | \
  ssh "$REMOTE" "
    set -e
    git config --global credential.helper store
    git credential approve
    cd \"\$HOME/$REPO_PATH\"
    GIT_TERMINAL_PROMPT=0 git fetch --quiet origin
    git reset --hard origin/main
    git clean -fd >/dev/null 2>&1 || true
    echo '  aligned to Gitea:' \$(git log --oneline -1)
    AIS_SCHEDULE='$SCHEDULE' bash \"\$HOME/$REPO_PATH/bin/bootstrap.sh\" | tail -16
  "
echo "✓ $REMOTE in GitOps (pull $SCHEDULE)."
