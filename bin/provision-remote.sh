#!/usr/bin/env bash
# provision-remote.sh — puts a remote machine on the standard and keeps it
# updated. Runs FROM a machine already set up (e.g.: the Mac).
#
# Default — relay (no Gitea on the remote; ssh only for this first run):
#   1. copies this machine's saved relay login (~/.config/ai-auth/relay-login,
#      0600) to the remote over the ssh stdin — never in argv or a file in /tmp;
#   2. installs ai-auth from the relay and runs `ai-auth setup --yes` there
#      (bundles, bootstraps, tools, steps of setup/manifest);
#   3. schedules update.sh, which from then on runs `ai-auth setup --update`.
#
# --gitops — the remote reaches Gitea and has the repo at ~/.config/ai-standards
#   (clone OR rsync copy with .git): read-only deploy token, credential in the
#   remote's store, fetch + reset --hard origin/main + clean, bootstrap.
#
# Usage:  bin/provision-remote.sh [--gitops] <user@host> [schedule]
#   schedule (optional): daily (default) | weekly | hourly | <N>m | <N>h
set -euo pipefail

MODE=relay
if [ "${1:-}" = --gitops ]; then MODE=gitops; shift; fi
REMOTE="${1:?uso: provision-remote.sh [--gitops] <user@host> [schedule]}"
SCHEDULE="${2:-daily}"
HOST="${GITEA_HOST:?GITEA_HOST not set — your forge host (e.g. gitea.example.com)}"
REPO_PATH="${AIS_REMOTE_PATH:-.config/ai-standards}"
TOKEN_NAME="${AIS_TOKEN_NAME:-ai-standards-deploy-$(echo "$REMOTE" | tr -c 'a-zA-Z0-9' '-')}"
LOGIN_FILE="${AI_AUTH_LOGIN_FILE:-$HOME/.config/ai-auth/relay-login}"

provision_relay() {
  [ -r "$LOGIN_FILE" ] || { echo "no saved relay login ($LOGIN_FILE): run 'ai-auth install' here and save the login, or use --gitops"; exit 1; }
  local relay
  relay=$(sed -n '1s/^# relay=//p' "$LOGIN_FILE")
  [ -n "$relay" ] && sed -n '2p' "$LOGIN_FILE" | grep -q '^user = "' \
    || { echo "$LOGIN_FILE is malformed — save the login again (ai-auth install)"; exit 1; }
  echo "→ provisioning $REMOTE through the relay ($relay)"
  # The login travels inside the script on ssh's stdin (printf %q), so it is
  # never in an argv (`ps`) on either side.
  {
    printf 'RELAY=%q\nSCHEDULE=%q\nLOGIN=%q\n' "$relay" "$SCHEDULE" "$(cat "$LOGIN_FILE")"
    cat <<'REMOTE_SCRIPT'
set -euo pipefail
umask 077
dir="$HOME/.config/ai-auth"
mkdir -p "$dir" && chmod 700 "$dir"
tmp=$(mktemp "$dir/.relay-login.XXXXXX")
printf '%s\n' "$LOGIN" >"$tmp" && mv -f "$tmp" "$dir/relay-login"
unset LOGIN
cli=$(mktemp "${TMPDIR:-/tmp}/ai-auth-cli.XXXXXX")
trap 'rm -f "$cli"' EXIT
curl -fsS --connect-timeout 10 --max-time 120 -K <(sed -n 2p "$dir/relay-login") "$RELAY/cli.sh" -o "$cli"
run() { # $1=label, rest=command → its summary lines; the last ones on failure
  local label=$1 out; shift
  echo "  → $label"
  if out=$("$@" </dev/null 2>&1); then
    printf '%s\n' "$out" | grep -E '^(→|  [✓!·+]|✅|⚠️|🔑)' || true
  else
    printf '%s\n' "$out" | tail -8; echo "  ✗ $label failed"; exit 1
  fi
}
run "ai-auth install" env AI_AUTH_RELAY="$RELAY" bash "$cli" install
export PATH="$HOME/.local/bin:$PATH"
run "ai-auth setup --yes" env AI_AUTH_RELAY="$RELAY" ai-auth setup --yes
bash "$HOME/.config/ai-standards/bin/install-schedule.sh" "$SCHEDULE"
REMOTE_SCRIPT
  } | ssh "$REMOTE" bash -s
  echo "✓ $REMOTE on the standard; update.sh $SCHEDULE runs ai-auth setup --update."
}

provision_gitops() {
  echo "→ obtaining local Gitea credential (git credential fill)"
  local creds user pass resp code body tok
  creds=$(printf 'protocol=https\nhost=%s\n\n' "$HOST" | git credential fill 2>/dev/null)
  user=$(printf '%s\n' "$creds" | sed -n 's/^username=//p')
  pass=$(printf '%s\n' "$creds" | sed -n 's/^password=//p')
  [ -n "$user" ] && [ -n "$pass" ] || { echo "no credential for $HOST on this machine"; exit 1; }

  echo "→ creating read-only deploy token '$TOKEN_NAME' (recreates if exists)"
  # Basic auth via stdin (-K - curl-config, NEVER argv — ps leak on the local
  # machine). curl -K - parses CONFIG syntax: user = "user:pass"; netrc syntax
  # (machine/login/password) only works with --netrc-file (validated via strace
  # + local capture, OSS review lane 3).
  mkcurlauth() { printf 'user = "%s:%s"\n' "$(printf '%s' "$user" | sed 's/["\\]/\\&/g')" "$(printf '%s' "$pass" | sed 's/["\\]/\\&/g')"; }
  mkcurlauth | curl -s -K - -X DELETE "https://$HOST/api/v1/users/$user/tokens/$TOKEN_NAME" >/dev/null 2>&1 || true
  resp=$(mkcurlauth | curl -s -w '\n%{http_code}' -K - -H 'Content-Type: application/json' \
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
      # Per-host secret store, SCOPED to the provisioned host (a global
      # credential.helper would change credential behavior for every host on
      # that machine). libsecret only when its helper binary exists (the
      # config write alone would succeed with a missing helper and break
      # every push); otherwise an in-memory cache with 1h timeout. Never
      # plaintext.
      if command -v git-credential-libsecret >/dev/null 2>&1; then
        git config --global credential.https://$HOST.helper libsecret
      else
        git config --global credential.https://$HOST.helper 'cache --timeout 3600'
      fi
      git credential approve
      cd \"\$HOME/$REPO_PATH\"
      GIT_TERMINAL_PROMPT=0 git fetch --quiet origin
      git reset --hard origin/main
      git clean -fd >/dev/null 2>&1 || true
      echo '  aligned to Gitea:' \$(git log --oneline -1)
      AIS_SCHEDULE='$SCHEDULE' bash \"\$HOME/$REPO_PATH/bin/bootstrap.sh\" | tail -16
    "
  echo "✓ $REMOTE in GitOps (pull $SCHEDULE)."
}

case "$MODE" in
  relay) provision_relay ;;
  gitops) provision_gitops ;;
esac
