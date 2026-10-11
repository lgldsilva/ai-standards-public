#!/usr/bin/env bash
# send-telegram.sh — envia mensagem pelo bot Telegram do homelab.
# Credenciais NUNCA ficam neste script: lidas do credentials file (ver SKILL.md).
# Uso:
#   send-telegram.sh "texto da mensagem"
#   echo "texto" | send-telegram.sh
#   send-telegram.sh --silent --chat-id <id> "texto"
set -euo pipefail

CHAT_ID_OVERRIDE=""
SILENT=0
HTML=0
ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --chat-id) CHAT_ID_OVERRIDE="$2"; shift 2 ;;
        --silent) SILENT=1; shift ;;
        --html) HTML=1; shift ;;
        --help|-h) sed -n '2,9p' "$0"; exit 0 ;;
        *) ARGS+=("$1"); shift ;;
    esac
done

# Lookup padrão do homelab (mesma ordem da skill gitea-pr e do agent git-ops)
CRED=""
for c in "${HOMELAB_CREDENTIALS:-}" \
         "/Volumes/owner/private-infra/credentials.md" \
         "$HOME/.config/homelab/credentials.md" \
         "$HOME/homelab/credentials.md"; do
    if [ -n "$c" ] && [ -f "$c" ]; then CRED="$c"; break; fi
done
if [ -z "$CRED" ]; then
    echo "erro: credentials file não encontrado (procurei \$HOMELAB_CREDENTIALS, /Volumes/owner/private-infra/credentials.md, ~/.config/homelab/credentials.md, ~/homelab/credentials.md)" >&2
    exit 1
fi

LINE=$(grep -m1 'telegram://' "$CRED" || true)
if [ -z "$LINE" ]; then
    echo "erro: linha telegram:// não encontrada em $CRED" >&2
    exit 1
fi

TOKEN=$(printf '%s' "$LINE" | sed 's|.*telegram://||; s|@.*||')
CHAT_ID="${CHAT_ID_OVERRIDE:-$(printf '%s' "$LINE" | sed 's|.*channels=||')}"
if [ -z "$TOKEN" ] || [ -z "$CHAT_ID" ]; then
    echo "erro: não consegui extrair token/chat_id da linha telegram:// em $CRED" >&2
    exit 1
fi

if [ "${#ARGS[@]}" -gt 0 ]; then TEXT="${ARGS[*]}"; else TEXT="$(cat)"; fi
if [ -z "$TEXT" ]; then
    echo "erro: mensagem vazia" >&2
    exit 1
fi

REQ=(-sS --max-time 20 -X POST "https://api.telegram.org/bot${TOKEN}/sendMessage"
     -d chat_id="${CHAT_ID}" --data-urlencode "text=${TEXT}")
[ "$SILENT" -eq 1 ] && REQ+=(-d disable_notification=true)
[ "$HTML" -eq 1 ] && REQ+=(-d parse_mode=HTML)

if ! RESP=$(curl "${REQ[@]}"); then
    echo "erro: falha de rede chamando a API do Telegram" >&2
    exit 1
fi

if printf '%s' "$RESP" | grep -q '"ok":true'; then
    echo "telegram: mensagem enviada (chat ${CHAT_ID})."
else
    echo "erro: API do Telegram recusou: ${RESP}" >&2
    exit 1
fi
