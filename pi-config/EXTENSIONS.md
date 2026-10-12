# Customizações do pi — plano de remoção

> Atualizado em: **2026-09-28** · pi **0.87.1** · hosts `owner-x570aorusultra` + `macbookpro`
> **Este arquivo agora vive no repo** (`~/.config/ai-standards/pi-config/EXTENSIONS.md`,
> symlinkado em `~/.pi/agent/`). Regra geral: toda extensão duplica algo que o pi
> ainda não tem nativamente. Após cada update do pi, cheque a coluna "Remover
> quando..." — quando a condição for verdadeira, mova a extensão para
> `extensions-backup/` e teste uma sessão (**não deletar**).
> Auditoria 2026-09-28: changelog 0.85→0.87.1 + catálogo pi.dev/packages (~5.400
> pacotes) cruzados com este inventário (ver seção "Equivalências no catálogo").

## Já removidas (em `extensions-backup/`, não voltar)

| Arquivo | Motivo da remoção |
|---|---|
| `qwen-token-plan.ts` | Provider `qwen-token-plan` (+ `-individual`) virou **nativo no 0.84.1**, mesmo nome e mesma chave no `auth.json`. O catálogo vem do pi.dev e atualiza sozinho (`pi update`). |
| `session-name.ts` | Duplicava o comando nativo `/name <name>` e o rename com `Ctrl+R` no seletor de sessões. |
| `auto-commit-on-exit.ts`, `custom-footer.ts`, `status-line.ts`, `model-status.ts` | Exemplos puros do `examples/extensions/` do pi, sem nenhuma modificação local. |
| `mac-system-theme.ts` | **Removida 2026-09-28.** No-op neste host (guard `process.platform !== "darwin"`); só servia ao Mac. |
| `trigger-compact.ts` | **Removida 2026-09-28.** O 0.86.0 trouxe `compaction.modelOverrides` nativo (`reserveTokens`/`keepRecentTokens` por modelo em `settings.json`). Gatilho de 80% da janela = `reserveTokens` = 20% da janela. O floor relativo de 60% era código morto (o teto de 90% nunca dominava). Config atual: 1M → 200000; codex 272K → 54000; kilo 256K → 51200; global 26000 (≈80% para 128–131K). |

## Restantes — condições de remoção

| Extensão | O que faz | Remover quando... | Como verificar |
|---|---|---|---|
| `todo.ts` | Ferramenta `todo` (list/add/toggle/clear) + `/todos-list` | O pi ganhar uma ferramenta `todo` **nativa** (até 0.87.1 não ganhou) — **ou** decidir adotar `@juicesharp/rpiv-todo` (ver equivalências) | `grep -rli todo <pi>/dist --include='*.js' \| grep -v highlight` |
| `notify.ts` | Notificação de terminal (OSC 777/99) quando o agente termina/espera input | Surgir setting nativa de notificação (até 0.87.1 não surgiu) — **ou** adotar `pi-notify` / `@bacnh85/pi-notify` | `grep -i notification <pi>/docs/settings.md` |
| `summarize.ts` | `/summarize`: resumo da sessão (uso: handoff). Modelo: `ctx.model ?? qwen-token-plan/qwen3.6-flash` | Houver resumo de sessão nativo distinto do `/compact` (branch summarization não conta) | `docs/sessions.md` |

## Equivalências no catálogo (auditoria 2026-09-28 — NÃO aplicadas ainda)

Levantamento do que já existe pronto no pi.dev/packages. Aplicar **uma de cada vez**,
com sessão de teste entre cada, movendo a extensão interna para `extensions-backup/`.

| Interna | Equivalente (downloads/sem) | Status |
|---|---|---|
| `todo.ts` | `@juicesharp/rpiv-todo@2.11` (64K) — overlay vivo que sobrevive a `/reload` e compaction | Candidato forte |
| `notify.ts` | `pi-notify@1.4` (OSC 777/99/9 + toast) ou `@bacnh85/pi-notify` (desktop+sons; eventos: conclusão/erro/aguardando input) | Candidato forte |
| `dirty-repo-guard.ts` | `@diegopetrucci/pi-dirty-repo-guard@0.1.11` — mesmo propósito exato | Candidato direto |
| `confirm-destructive.ts` | `cc-safety-net@2.4` (11K) — hook CLI; bloqueia comandos destrutivos **e** acesso a arquivos de segredo | Candidato forte (cobre mais) |
| `statusline` + `statusline-command.sh` | `pi-powerline-footer@0.18` (26K); alternativa `pi-status-footer` (model/thinking/tokens/TPS/cache/context) | Candidato forte |
| `subagent/` (fork local) | **REMOVIDO em 2026-10-12** → substituído pelo pacote `pi-subagent-manager@0.27` (hierárquico, inspeção ao vivo via `/agents tree` e steering manual) | Feito (desktop); avaliar a mesma troca no Mac/homelab |
| `git-checkpoint.ts` + `undo.ts` | `@bacnh85/pi-checkpoint` (undo/redo git-backed por turno) ou família `pi-undo-*` | Adoção baixa (~500–700/sem) — trocar só se a manutenção incomodar |
| `bookmark.ts` | `pi-bookmark@0.1.5` (`/pin` `/unpin` `/bookmarks`) | Marginal (28/sem) |
| `handoff.ts`/`summarize.ts` | `pi-blitz-handoff@1.2.4` | **Manter interna** (57/sem, sem prova de maturidade) |
| `preset.ts` | — nada equivalente | Manter |
| `tools.ts` | — nativo só tem `defaultTools` estático | Manter |
| `plan-mode/` (endurecida) | `@narumitw/pi-plan-mode@0.58` (7K, /plan Codex-like) | Só trocar se validar que o pacote mantém guard de composição de comandos (o upstream do pi removeu o nosso) |
| `ai-memory-pi.ts` | `pi-memory@0.4.2` (qmd) | **Manter** — integração do projeto ai-memory (MCP, outras harnesses); trocar desconectaria do resto |
| `ssh.ts` | `pi-better-harness@0.12` (bundle: sandbox de escrita + subagents + bg tasks + SSH + goals + plans) ou `@99percentpeople/pi-ssh-remote` | Bundle interessante, mas jovem (2.7K/sem) — observar |
| `context-mode` (npm) | `billion-context-pi@0.1.82` (19K, cross-harness: pi+OpenCode+Codex+Claude Code) ou `pi-diet` (novo, leve) | billion-context só vale se adotado nas outras harnesses também |

Oportunidades sem equivalente interno: `@juicesharp/rpiv-ask-user-question@2.11`
(92K, perguntas estruturadas com opções tipadas), `pi-goal-x` (49K, /goal autônomo),
`@plannotator/pi-extension` (35K, review de planos/PRs com anotações),
`pi-background-tasks@2.6.8` (10.7K), `pi-btw` (12.8K, conversas laterais),
`agent-comms` (5.5K, mesh TCP entre harnesses — cruza com o messaging do ai-memory).

## Diferenças de comportamento que valem teste

- **`plan-mode/`**: versão endurecida (sincronizada do mac em 2026-08-28) —
  `UNSAFE_COMPOSITION_PATTERNS` bloqueia pipes, `;`, `&`, `$()`, backticks,
  newline, interpretadores (bash/python/node/perl/ruby/php/osascript) e
  `curl`/`wget` dentro do modo plano; `env`/`printenv`/`curl`/`wget -O -` saíram
  do allowlist "seguro". O exemplo upstream **não** tem esse guard — não
  sobrescrever pelo upstream. Os `.bak-upstream` antigos saíram do diretório
  (estão em `extensions-backup/plan-mode/`).
- **Hardening de 2026-09-28 no repo** (aplicadas ao portar para o git, com o
  scanner Mimosa): `undo.ts` usa `execFileSync` com array de args (sem shell);
  `subagent/agents.ts` ganhou guard de fronteira de path na descoberta de agentes.

## Sem previsão de equivalente nativo (manter sem revisão)

`ai-memory-pi.ts`, `handoff.ts`, `preset.ts`, `ssh.ts`, `plan-mode/`,
`bookmark.ts`, `confirm-destructive.ts`, `dirty-repo-guard.ts`,
`git-checkpoint.ts`, `tools.ts`, `undo.ts` — exemplos do pi adaptados ou
integração de projeto; revisar só se quebrarem após update.
*(A revisão de catálogo de 2026-09-28 está na seção "Equivalências" acima e
não invalida esta regra: nada aí é nativo.)*

**Nota sobre `ai-memory-pi.ts`:** é **gerado** por
`ai-memory install-hooks --agent pi --apply` (o header do arquivo proíbe edição
manual). Fica como arquivo real em `extensions/` (não symlink) e **não vai para o
git** — regenerar com o comando, nunca versionar.

## Diferenças por host (intencionais, não "sincronizar")

| Item | `macbookpro` | `x570aorusultra` (desktop) | `homelab` (homeserver) |
|---|---|---|---|
| `subagent/` (fork local) | não tem — usa o pacote `pi-subagents` | **removido** — agora `pi-subagent-manager` via `settings.json` → packages | não tem — usa o pacote `pi-subagents` |
| extensões locais (arquivos reais) | `mac-system-theme.ts`, `herdr-agent-state.ts` | — | `herdr-agent-state.ts` (mac-system-theme/trigger-compact foram p/ backup: no-op/obsoletos no Linux) |
| `settings.json` | **arquivo local** (não symlink): `zai`/`glm-5.3`, thinking `off`, trust `ask`; compaction.modelOverrides injetado em 28/09/2026 | symlink do `pi-config/settings.json`: `zai`/`glm-5.3`, thinking `high`, trust `always` | **arquivo local** (não symlink): `zai`/`glm-5.3`, thinking `xhigh`, trust `ask`; compaction.modelOverrides injetado em 28/09/2026 |
| pacotes npm | pins antigos (atualização pendente: `npm install --legacy-peer-deps` em `~/.pi/agent/npm` após subir os pins) | pins novos (mcp-adapter 3.1.0 etc.) | pins antigos, iguais aos do Mac (atualização pendente) |
| `models.json` → providers | só `ollama` | + `b-ai`, `alibaba`, `deepseek`, `kilo-gateway`, `ollama-local`, `openrouter` | conferir no host |
| caminhos | `/Users/tester/...` | `/home/owner/...` | `/home/owner/...` |

## Pacotes npm (estado em 2026-09-28, pi 0.87.1)

Atualizados em 2026-09-28 (`pi list` e smoke test validados): `pi-mcp-adapter`
2.26→**3.1.0** (major), `pi-web-access` 0.23→**0.33.0**, `pi-lens` 4.0.1→**4.3.0**,
`pi-context-view` 0.4.2→**0.6.0**, `@monotykamary/pi-tps` 1.3.8→**1.3.13**.
Removidos como órfãos (não eram dependência de nada nem importados): `pi-subagents`,
`pi-sandbox`. `better-sqlite3` segue fixado em 13.0.3 via `overrides`.

**Precisa de `--legacy-peer-deps`**: `@vigolium/piolium@0.0.15` declara peer
`@earendil-works/pi-ai@^0.74.0` e `pi-mcp-adapter@3.1.0` declara `^0.87.1` —
conflito insolúvel (os peers são `peerOptional`; em runtime quem fornece é o pi
global). Instalação:

```bash
cd ~/.pi/agent/npm && npm install --no-audit --no-fund --legacy-peer-deps
```

Scripts de instalação bloqueados pelo `allowScripts` do npm 12 (não afetam o pi):
`context-mode` (healing de outras harnesses/Windows), `@ast-grep/cli` (binário já
vem no pacote `cli-linux-x64-gnu`), `glimpseui`, `better-sqlite3` (pré-build
`linux-x64.node` já embutido — verificado com `require('better-sqlite3')`).

## Qwen Token Plan — como ficou

- `auth.json` → `qwen-token-plan` mantido (`pi auth check --provider qwen-token-plan` → `ready`).
- Catálogo nativo (17 modelos) cacheado em `models-store.json`; conferir:
  ```bash
  python3 -c "import json;d=json.load(open('$HOME/.pi/agent/models-store.json'));print([m['id'] for m in d['qwen-token-plan']['models']])"
  ```
- `presets.json`: `explore`/`free` → `qwen-token-plan/deepseek-v4-flash-0731`,
  `qwen` → `qwen-token-plan/qwen3.8-max`. Todos resolvem contra o catálogo nativo.
  (`subagent-models.json` saiu de cena em 2026-10-12 junto com a extensão
  `subagent/`; overrides por agente agora são os YAML do pi-subagent-manager
  em `~/.pi/agent/subagent-manager/agents/`.)

## Compaction — substituição da trigger-compact (2026-09-28)

`settings.json` → `compaction.modelOverrides` (`provider/modelId` exato e
case-sensitive; gatilho nativo = `contextWindow − reserveTokens`):

| Modelo | Janela | reserveTokens | Gatilho |
|---|---|---|---|
| `zai/glm-5.3` (default) | 1M | 200000 | 800K (80%) |
| `qwen-token-plan/deepseek-v4-flash-0731` (explore/free/scout) | 1M | 200000 | 800K |
| `qwen-token-plan/qwen3.8-max` (qwen) | 1M | 200000 | 800K |
| `deepseek/deepseek-v4-{flash,pro}` | 1M | 200000 | 800K |
| `kimi-coding/k3` (kimi) | 1M | 200000 | 800K |
| `openai-codex/gpt-5.6-{terra,luna}` (plan/implement/etc.) | 272K | 54000 | ~218K |
| `kilo-gateway/auto/free` | 256K | 51200 | ~205K |
| global (demais 128–131K) | — | 26000 | ~80% |

Nuance da doc oficial: `reserveTokens` também limita o orçamento de output do
resumo de compaction (capado pelo max output tokens do modelo). Adicionar
modelo novo com janela grande → incluir em `modelOverrides` com 20% da janela.

## Checklist pós-update do pi

1. Ler https://pi.dev/news (changelog) comparando com as tabelas acima.
2. Rodar os "Como verificar" das extensões restantes.
3. Smoke test: `pi --model qwen-token-plan/qwen3.8-max -p 'Responda apenas: OK' --no-session -nt`
4. Conferir que nada falhou ao carregar pacotes/extensões:
   `pi list` e `pi -p hi --no-session -nt 2>/tmp/err; grep -i error /tmp/err`
5. Se removeu algo, mover para `extensions-backup/` e usar uma sessão antes de limpar o backup.

## Notas de compatibilidade (0.85–0.87)

- 0.87.0 (breaking p/ extensões): `shouldStopAfterTurn` removido → `finishTurn`;
  `SessionManager` canônico; `ContextEditEntry` no union de `SessionEntry`. Nenhuma
  extensão local usa essas APIs — sem impacto.
- 0.86.0 (breaking p/ providers custom): streams de provider recebem `TranscriptContext`.
  Sem provider custom aqui — sem impacto.
- **`undo.ts`**: não existe `/undo` nativo no pi — manter (ou família `pi-undo-*`, ver equivalências).
- Comparar extensão local com upstream (para saber se é exemplo puro):
  ```bash
  P=~/.npm-global/lib/node_modules/@earendil-works/pi-coding-agent/examples/extensions
  diff -q ~/.pi/agent/extensions/foo.ts $P/foo.ts
  ```

## Sincronização entre hosts (a partir de 2026-09-28)

**Versionado no repo `ai-standards`** (Gitea: `owner/ai-standards`):
extensões em `pi-extensions/` e config em `pi-config/` — ver
`pi-config/README.md`. Em cada host, `~/.pi/agent/extensions/*` e os 4 arquivos
de `pi-config/` são **symlinks** para o checkout do repo; editar é commitar.

- Fluxo: editar → branch → PR no Gitea → merge → `git pull` nas máquinas.
- **Layout por host (convertido em 28/09/2026):** no desktop os 4 arquivos de
  `pi-config/` são symlinks; no Mac e no homelab só `EXTENSIONS.md` e `presets.json`
  são symlinks — o `settings.json` deles é **arquivo
  local** (campos por-host) que recebe à mão os blocos comuns (compaction,
  packages). Estado por host em `pi-config/README.md`.
- **Nunca versionar** `auth.json`, `models.json` (tem apiKey), `models-store.json`,
  `mcp.json` (tokens), sessões, nem `ai-memory-pi.ts` (gerado).
- Instalação em host novo: clone do repo em `~/.config/ai-standards`, depois os
  symlinks conforme `pi-config/README.md`.
