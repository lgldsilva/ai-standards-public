---
name: telegram-notify
description: >-
  Send Telegram messages/notifications through the owner's homelab bot (credentials
  read from the homelab credentials file, never hardcoded). Use when the user
  asks to send a message/report/alert to Telegram or when an automation should
  notify him (job finished, build done, WOL wake, backup result, etc.).
disable-model-invocation: true
---

# Telegram notify — homelab bot

Send messages to the owner's private Telegram chat via the bot already used by
Watchtower. **Credentials never appear in code, examples, logs or commit
messages** — the script reads them from the credentials file at send time.

## Send (one line)

```bash
~/.config/ai-standards/skills/telegram-notify/scripts/send-telegram.sh "backup terminou: OK (12 arquivos, 3.2 GB)"
```

Exit 0 plus `telegram: mensagem enviada (chat <id>)` on success; non-zero with
the API error body on failure. Plain text by default (no Markdown escaping
problems). Use `--html` only when deliberately formatting with `<b>/<i>/<code>`.

## Options

| Flag | Effect |
| --- | --- |
| `--chat-id <id>` | override destination chat (default: from credentials) |
| `--silent` | deliver without notification sound (`disable_notification`) |
| `--html` | `parse_mode=HTML` |
| (no args) | read the message from stdin |

## Credentials lookup (same order as `gitea-pr` and the `git-ops` agent)

1. `$HOMELAB_CREDENTIALS` (if set)
2. `/Volumes/owner/private-infra/credentials.md` (Mac, when the homeserver share is mounted)
3. `~/.config/homelab/credentials.md`
4. `~/homelab/credentials.md`

The file must contain one line in the shoutrrr/Watchtower format:

```
telegram://<bot-token>@telegram?channels=<chat-id>
```

If the script fails with "credentials file não encontrado" or "linha
telegram:// não encontrada", the host is missing the synced credential line —
add that single line (file chmod 600) to one of the paths above. Do not paste
tokens into scripts, shell history, or other files.

## Agent notes

- Telegram hard-caps messages at 4096 chars; the script does not chunk — keep
  automation summaries short.
- Never log the token: the script never prints the credentials line and the
  API response does not contain it.
- This is fire-and-forget delivery (no read receipt); for critical alarms pair
  it with the source of truth (logs, monitoring).
