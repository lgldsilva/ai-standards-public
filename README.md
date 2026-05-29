# ai-standards

**Fonte única de instruções e padrões de engenharia** para todos os agentes de IA
e todos os projetos do the owner, compartilhada entre máquinas via Git.

## O problema que isto resolve

Cada agente (Claude Code, Codex, Gemini CLI, opencode, Copilot, Crush, cagent, Cursor)
guardava suas instruções em local e formato próprios. Resultado: conhecimento duplicado,
divergência (drift) entre agentes e nenhum lugar único definindo os padrões de engenharia.

Aqui, **edita-se em um só lugar** e propaga-se para todos.

## Regra de ouro

> ✋ **Edite APENAS os arquivos deste repositório.**
> As versões em `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`,
> `~/.config/opencode/opencode.jsonc` etc. são **geradas/apontadas** por `bin/sync-agents.sh`.
> Editar essas cópias é trabalho perdido — o próximo sync sobrescreve.

## Estrutura

```
AGENTS.md            ← ponto de entrada universal (índice)
core/                ← regras que valem para tudo (perfil, memória, git, SOLID, testes, qualidade)
stacks/              ← apêndices concretos por linguagem (java, go, react)
git-hooks/           ← hooks git que FAZEM CUMPRIR os padrões (core.hooksPath global)
bin/                 ← automação (sync, bootstrap, update, doctor, new-worktree)
standards.env.example← variáveis de ambiente (Sonar/depcheck); copie p/ standards.env (gitignored)
```

## Instalação numa máquina nova

> 📦 Guia completo por SO (Windows / macOS / Linux) e deploy no servidor: **[INSTALL.md](./INSTALL.md)**.

```bash
git clone <url-do-gitea>/ai-standards ~/.config/ai-standards
~/.config/ai-standards/bin/bootstrap.sh          # macOS/Linux
# Windows:  pwsh %USERPROFILE%\.config\ai-standards\bin\bootstrap.ps1
```

O `bootstrap.sh`:
1. roda `sync-agents.sh` (propaga instruções para cada agente presente na máquina);
2. ativa os git hooks globais (`core.hooksPath`);
3. cria `standards.env` a partir do exemplo (se não existir);
4. opcionalmente instala um cron para `update.sh`.

## Fluxo de manutenção (GitOps)

```bash
# 1. editar um arquivo aqui (ex.: core/50-testes.md)
# 2. versionar
git add . && git commit -m "docs(testes): elevar cobertura mínima para 92%"
git push
# 3. aplicar nas máquinas
ai-standards update      # = git pull + sync-agents.sh   (ou via cron)
```

## Comandos

| Comando | O que faz |
|---|---|
| `bin/sync-agents.sh` | Propaga as instruções para todos os agentes presentes (idempotente) |
| `bin/sync-agents.sh --check` | Só reporta drift, não altera nada (usado pelo doctor) |
| `bin/sync-agents.sh --dry-run` | Mostra o que mudaria |
| `bin/doctor.sh` | Diagnóstico: agentes apontando para a fonte? hooks ativos? |
| `bin/update.sh` | `git pull` + `sync-agents.sh` (alvo do agendamento) |
| `bin/install-schedule.sh <quando>` | Agenda o pull: `daily`·`weekly`·`hourly`·`<N>m`·`<N>h`·`off`. O bootstrap já chama (`daily`) |
| `bin/new-worktree.sh <nome>` | Cria worktree **sempre a partir da `main` atualizada** |
| `bin/bootstrap.sh` | Instalação inicial completa (inclui o agendamento) |
| `bin/provision-remote.sh <user@host> [escala]` | Habilita **GitOps** num ambiente remoto: token de deploy read-only + credencial + clone + bootstrap |

### GitOps em vários ambientes
Rode a partir de uma máquina que já tenha credencial do Gitea (ex.: o Mac):
```bash
bin/provision-remote.sh owner@203.0.113.100 daily
```
Cria um token **read-only** dedicado, configura o remoto para puxar do Gitea e agenda o pull.
Pré-requisitos no remoto: repo em `~/.config/ai-standards`, resolver `gitea.homeserver.lan`
(`/etc/hosts`) e confiar na CA do Gitea (trust store) — veja a seção do homeserver no INSTALL.

> O `bootstrap` **agenda o pull automaticamente** em toda máquina — **launchd** no macOS, **cron** no Linux, **Tarefa Agendada** no Windows. Default: **`daily`** (3h da manhã). Configurável:
> - escala: `daily` · `weekly` · `hourly` · `30m` · `6h` · `off`
> - exemplo: `bin/install-schedule.sh weekly` · ajuste a hora com `AIS_SCHEDULE_HOUR=4`
> - no bootstrap: `AIS_SCHEDULE=weekly bin/bootstrap.sh` · desative com `AIS_NO_SCHEDULE=1`

## Agentes cobertos

| Agente | Mecanismo | Automático? |
|---|---|---|
| Claude Code | `@import` em `~/.claude/CLAUDE.md` | ✅ |
| Codex | `@import` em `~/.codex/AGENTS.md` | ✅ |
| opencode | `instructions[]` em `opencode.jsonc` | ✅ |
| Gemini CLI | bloco gerado em `~/.gemini/GEMINI.md` | ✅ |
| Crush | `context_paths` (best-effort) | ⚠️ |
| GitHub Copilot CLI | cópia de instruções (best-effort) | ⚠️ |
| Cursor | User Rules é só UI; por-projeto via `.cursor/rules/` | 📄 manual |
| cagent | baseado em store; sem arquivo de instrução simples | 📄 manual |

## Máquinas

- **macbookpro** (macOS) — máquina principal de desenvolvimento.
- **homeserver** (`203.0.113.100`, Linux, usuário `owner`) — homeserver com agentes integrados ao ai-memory.

Mesma fonte, mesmo `bootstrap.sh`. Scripts são portáteis (`$HOME`, detecção de SO) e só tocam nos agentes presentes em cada máquina.
