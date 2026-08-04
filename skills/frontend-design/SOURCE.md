# Provenance

| Field | Value |
|---|---|
| Upstream | [anthropics/skills](https://github.com/anthropics/skills) → `skills/frontend-design` |
| skills.sh | https://www.skills.sh/anthropics/skills/frontend-design |
| Installs (leaderboard) | ~726K (#2 overall) |
| License | Apache-2.0 (`LICENSE.txt`) |
| Vendored into ai-standards | 2026-07-31 |

Vendored so every agent harness (Claude, Grok, Codex, OpenCode, …) gets the same
skill via `bin/sync-agents.sh`. To refresh from upstream:

```bash
curl -fsSL https://raw.githubusercontent.com/anthropics/skills/main/skills/frontend-design/SKILL.md \
  -o ~/.config/ai-standards/skills/frontend-design/SKILL.md
```
