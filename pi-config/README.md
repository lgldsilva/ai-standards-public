# pi-config — configuração versionada do pi

> Criado em 2026-09-28. Fonte canônica da config do pi (desktop + Mac).
> Fluxo: editar aqui → commit → PR no Gitea → merge → `git pull` nas máquinas.

## O que há aqui

| Arquivo | Papel | Instalação |
|---|---|---|
| `EXTENSIONS.md` | Inventário/plano de remoção das extensões e equivalências do catálogo | symlink → `~/.pi/agent/EXTENSIONS.md` (2 hosts) |
| `settings.json` | Settings do pi (packages, compaction, subagents, tema) | **snapshot do desktop**; o Mac mantém `settings.json` **local** (ver "Campos por host") |
| `presets.json` | Presets (`/preset`, `--preset`, Ctrl+Shift+U) | symlink → `~/.pi/agent/presets.json` (2 hosts) |
| `subagent-models.json` | Overrides de modelo por subagente | symlink → `~/.pi/agent/subagent-models.json` (2 hosts) |

As extensões de código vivem em `../pi-extensions/` (mesma mecânica de symlink).

## NUNCA versionar (fica local em `~/.pi/agent/`)

- `auth.json` — segredos de providers
- `models.json` — tem `apiKey` (kilo-gateway, ollama*) e catálogo por host
- `models-store.json` — cache de catálogos (grande, volátil)
- `mcp.json` — tokens/segredos de servidores MCP
- `sessions/`, `logs/`, `crashes.json`
- `ai-memory-pi.ts` (em `extensions/`) — **gerado** por `ai-memory install-hooks --agent pi --apply`;
  o header do arquivo proíbe edição manual. Regenerar com o comando, não versionar.

## Campos por host em `settings.json` (não sincronizar às cegas)

| Campo | `macbookpro` | `x570aorusultra` (desktop) | `homelab` (homeserver) |
|---|---|---|---|
| `instructions` | `@/Users/tester/.config/ai-standards/AGENTS.md` | `@/home/owner/.config/ai-standards/AGENTS.md` | `@/home/owner/.config/ai-standards/AGENTS.md` |
| `defaultProvider`/`defaultModel` | `zai` / `glm-5.3` (igual ao desktop desde 28/09/2026) | `zai` / `glm-5.3` | `zai` / `glm-5.3` |
| `defaultThinkingLevel` | `off` | `high` | `xhigh` |
| `defaultProjectTrust` | `ask` | `always` | `ask` |
| pacotes npm | pins antigos (mcp-adapter 2.26, web-access 0.23, lens 4.0.1, context-view 0.4.2, + `pi-subagents@0.50.0` intencional) | pins novos (mcp-adapter 3.1.0 etc.) | pins antigos, iguais aos do Mac (atualização pendente) |

Como o `settings.json` do Mac e do homelab é arquivo **local**, mudanças comuns
(compaction, packages) precisam ser replicadas à mão neles — feito em 28/09/2026
(bloco `compaction.modelOverrides` injetado nos dois). Se um dia os campos
por-host convergirem, vale symlinkar o arquivo e deletar esta tabela.

## Diferenças intencionais vs upstream dos exemplos do pi

- `pi-extensions/plan-mode/` — versão endurecida com `UNSAFE_COMPOSITION_PATTERNS`
  (bloqueia pipes/`;`/`&`/`$()`/backticks/newline/interpretadores/`curl`/`wget`).
  O exemplo upstream do pi NÃO tem esse guard — não sobrescrever.
- `pi-extensions/undo.ts` — usa `execFileSync` com array de args (sem shell).
- `pi-extensions/subagent/agents.ts` — guard de fronteira de path na descoberta
  de agentes (exigência do scanner Mimosa).
- Backups dos upstreams em `~/.pi/agent/extensions-backup/` (fora do git).
