# Runbook — new machine / re-sync an existing one

Applies to every host (macbookpro, homeserver, CachyOS desktop,
WSL). Everything is **GitOps**: clone the repos, run their
bootstrap, never `scp` configs between hosts — the repos are the source of truth.

Supersedes the 2026-09 Linux host hand-sync notes (they installed semidx and copied
`opencode.json` over `scp`; both are obsolete).

## 1. Prerequisites

```bash
# CachyOS/Arch
sudo pacman -S --needed base-devel git jq python nodejs npm openssh
# Debian/DietPi
sudo apt install -y git jq python3 nodejs npm openssh-client
# macOS: Homebrew + `brew install git jq python node`
```

Internal hosts resolve via the homelab AdGuard on the LAN. Off-LAN (or on a host
that does not use AdGuard as DNS), pin them in `/etc/hosts` to the homeserver:

```bash
echo "203.0.113.100 git.example.com aimemory.example.com sonar.example.com" \
  | sudo tee -a /etc/hosts
```

Trust the homelab CA (Gitea/ai-memory use it) — `dotfiles-scripts/shell/ca-trust.sh`
exports it for shells; system trust store per OS as usual.

## 2. Clone the repos (Gitea `owner/*`)

| Repo | Path | Bootstrap |
| --- | --- | --- |
| `ai-standards` | `~/.config/ai-standards` | `bin/bootstrap.sh` (hooks, agents, schedule) |
| `dotfiles-scripts` | `~/.config/dotfiles-scripts` | `bin/bootstrap.sh` (+ `bootstrap-zsh.sh`, `install-tools.sh` as needed) |
| `opencode-config` | `~/.config/opencode` | none — cloned in place; `ai-standards` sync wires it |
| `ai-jail-config` | `~/.config/ai-jail-config` | see its INSTALL |

```bash
G=https://git.example.com/owner
git clone $G/ai-standards      ~/.config/ai-standards
git clone $G/dotfiles-scripts  ~/.config/dotfiles-scripts
git clone $G/opencode-config   ~/.config/opencode        # before any opencode run creates the dir
~/.config/ai-standards/bin/bootstrap.sh
~/.config/dotfiles-scripts/bin/bootstrap.sh
```

For a headless host you manage from the Mac, `bin/provision-remote.sh <user@host>`
does all of it through the relay (`ai-auth setup` + schedule) and the host then
updates itself with no ssh and no Gitea; `--gitops` creates a read-only deploy
token and keeps the host on Gitea instead.

## 3. Secrets (never in git)

Pushed **from the Mac** to the new host (scp, never git):

- `~/.config/zsh/secrets.env` (chmod 600) — API keys: `dotfiles-scripts/bin/sync-secrets.sh <user@host>`.
- Crush providers/keys: `dotfiles-scripts/bin/sync-crush.sh <user@host> [--mcp=mac|keep]`
  (the repo's `crush/crush.json.template` is redacted).
- `~/.local/share/ai-memory/hook.env` — ai-memory token (pipe it over SSH, do not paste).

## 4. Existing machine — re-sync after upstream changes

```bash
ai-standards update                               # git pull (relay bundle: ai-auth setup --update) + sync-agents.sh; also runs on schedule
~/.config/dotfiles-scripts/bin/update.sh          # git pull --ff-only + bootstrap
git -C ~/.config/opencode pull --ff-only
~/.config/ai-standards/bin/sync-agents.sh --check # expect no drift
```

`sync-agents.sh` also removes dangling skill links left by deleted/renamed skills.

## 5. Machine-local config the repos do not own — checklist

These live in each harness's own files and drift per machine. Check after a
standards change (e.g. semidx archived — confirm its MCP stays off):

- [ ] **Claude:** `~/.claude.json` MCP entries; project-scope `~/.mcp.json`; and
      `enabledMcpjsonServers` in `~/.claude/settings.local.json` — a server listed
      there is re-enabled even when `~/.claude.json` disables it.
- [ ] **Antigravity:** `~/.gemini/antigravity-cli/mcp_config.json` (`"disabled": true`)
      and `settings.json` `enabledMcpjsonServers`.
- [ ] **Codex** `~/.codex/config.toml`, **Kimi** `~/.kimi-code/mcp.json` + `config.toml`
      allow-lists, **pi** `~/.pi/agent/mcp.json`, **Crush** `~/.config/crush/crush.json`.
- [ ] **`~/AGENTS.md`** must not exist with an ai-memory block (`--check` warns).
- [ ] `~/.ssh/config` host aliases point at current IPs (homeserver `203.0.113.100`).

## 6. Verify

```bash
~/.config/ai-standards/bin/doctor.sh
~/.config/ai-standards/tests/run.sh
for r in ~/.claude/skills ~/.agents/skills ~/.grok/skills ~/.codex/skills ~/.copilot/skills ~/.zcode/skills; do
  [ -d "$r" ] && find "$r" -maxdepth 1 -type l ! -exec test -e {} \; -print
done                                              # expect no output (no dangling links)
claude -p "Responda apenas OK"; opencode run --agent plan "Responda apenas OK"
```
