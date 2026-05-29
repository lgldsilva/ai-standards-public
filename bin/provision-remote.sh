#!/usr/bin/env bash
# provision-remote.sh — habilita GitOps do ai-standards numa máquina remota.
# Roda a PARTIR da máquina que já tem credencial do Gitea (ex.: o Mac).
#
# O que faz (idempotente):
#   1. cria um token de deploy READ-ONLY no Gitea (via git credential fill — não expõe senha);
#   2. injeta a credencial no credential store do remoto (via stdin, fora de argv/log);
#   3. converte o diretório remoto em clone GitOps (fetch + reset --hard origin/main + clean);
#   4. roda o bootstrap remoto (hooks globais + sync + agendamento).
#
# Uso:  bin/provision-remote.sh <user@host> [schedule]
#   schedule (opcional): daily (default) | weekly | hourly | <N>m | <N>h
#
# Pré-requisitos no remoto: já ter o repo em ~/.config/ai-standards (clone OU cópia rsync com .git),
#   resolver gitea.homeserver.lan (/etc/hosts) e confiar na CA do Gitea (trust store).
set -euo pipefail

REMOTE="${1:?uso: provision-remote.sh <user@host> [schedule]}"
SCHEDULE="${2:-daily}"
HOST="${GITEA_HOST:-gitea.homeserver.lan}"
REPO_PATH="${AIS_REMOTE_PATH:-.config/ai-standards}"
TOKEN_NAME="${AIS_TOKEN_NAME:-ai-standards-deploy-$(echo "$REMOTE" | tr -c 'a-zA-Z0-9' '-')}"

echo "→ obtendo credencial do Gitea local (git credential fill)"
creds=$(printf 'protocol=https\nhost=%s\n\n' "$HOST" | git credential fill 2>/dev/null)
user=$(printf '%s\n' "$creds" | sed -n 's/^username=//p')
pass=$(printf '%s\n' "$creds" | sed -n 's/^password=//p')
[ -n "$user" ] && [ -n "$pass" ] || { echo "sem credencial para $HOST nesta máquina"; exit 1; }

echo "→ criando token de deploy read-only '$TOKEN_NAME' (recria se existir)"
curl -s -u "$user:$pass" -X DELETE "https://$HOST/api/v1/users/$user/tokens/$TOKEN_NAME" >/dev/null 2>&1 || true
resp=$(curl -s -w '\n%{http_code}' -u "$user:$pass" -H 'Content-Type: application/json' \
  -X POST "https://$HOST/api/v1/users/$user/tokens" \
  -d "{\"name\":\"$TOKEN_NAME\",\"scopes\":[\"read:repository\"]}")
code=$(printf '%s' "$resp" | tail -1); body=$(printf '%s' "$resp" | sed '$d')
tok=$(printf '%s' "$body" | { command -v jq >/dev/null && jq -r '.sha1 // empty' || sed -n 's/.*"sha1":"\([^"]*\)".*/\1/p'; })
[ -n "$tok" ] || { echo "falha ao criar token (HTTP $code): $(printf '%s' "$body" | head -c 200)"; exit 1; }
echo "  ✓ token criado (HTTP $code)"

echo "→ configurando GitOps no remoto $REMOTE"
printf 'protocol=https\nhost=%s\nusername=%s\npassword=%s\n\n' "$HOST" "$user" "$tok" | \
  ssh "$REMOTE" "
    set -e
    git config --global credential.helper store
    git credential approve
    cd \"\$HOME/$REPO_PATH\"
    GIT_TERMINAL_PROMPT=0 git fetch --quiet origin
    git reset --hard origin/main
    git clean -fd >/dev/null 2>&1 || true
    echo '  alinhado ao Gitea:' \$(git log --oneline -1)
    AIS_SCHEDULE='$SCHEDULE' bash \"\$HOME/$REPO_PATH/bin/bootstrap.sh\" | tail -16
  "
echo "✓ $REMOTE em GitOps (pull $SCHEDULE)."
