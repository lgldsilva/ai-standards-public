# ai-standards

**Fonte única de instruções e padrões de engenharia** para todos os agentes de IA
e todos os projetos do the owner, compartilhada entre máquinas via Git.

## O problema que isto resolve

Cada agente (Claude Code, Codex, Grok CLI, OpenCode, Crush, Gemini CLI, Copilot, Cursor, …)
guardava suas instruções em local e formato próprios. Resultado: conhecimento duplicado,
divergência (drift) entre agentes e nenhum lugar único definindo os padrões de engenharia.

Aqui, **edita-se em um só lugar** e propaga-se para todos.

## Regra de ouro

> ✋ **Edite APENAS os arquivos deste repositório.**
> As versões em `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.grok/AGENTS.md`,
> `~/.gemini/GEMINI.md`, `~/.config/opencode/opencode.json` etc. são
> **geradas/apontadas/symlink** por `bin/sync-agents.sh`.
> Editar essas cópias é trabalho perdido — o próximo sync sobrescreve.

### Paths absolutos (obrigatório)

Links markdown e paths de scripts/skills **devem** usar a forma
`~/.config/ai-standards/...` (a partir do home). **Proibido** `./` / `../` entre
docs deste repo: o Grok carrega `AGENTS.md` via symlink em `~/.grok/AGENTS.md` e
paths relativos resolvem sob `~/.grok/` (inexistente).

## Estrutura

```
AGENTS.md            ← ponto de entrada universal (índice)
core/                ← essencial — carregado por todos os agentes em toda sessão
ref/                 ← referência — consultado sob demanda (semidx, tokens, sonar-ce-ci)
stacks/              ← apêndices por linguagem — consultados sob demanda (java, go, react)
scripts/             ← validate.sh, validate-go.sh, sonar/ (CE efêmero + artefatos PR)
templates/gitea/     ← snippets de workflow (ci-sonar-job.yml.snippet)
git-hooks/           ← hooks git que FAZEM CUMPRIR os padrões (core.hooksPath global)
bin/                 ← automação (sync, bootstrap, update, doctor, new-worktree)
standards.env.example← variáveis de ambiente (Sonar/depcheck); copie p/ standards.env (gitignored)
```

### Sonar CE na CI (compartilhado)

```bash
# Vendor scripts into a project (run from any machine with ai-standards):
~/.config/ai-standards/scripts/sonar/install-into-repo.sh /path/to/repo
# Spec: ref/80-sonar-ce-ci.md
# Snippet: templates/gitea/ci-sonar-job.yml.snippet
```

## Instalação numa máquina nova

```bash
# 1. clonar (ajuste a URL do seu Gitea)
git clone https://gitea.homeserver.lan/owner/ai-standards ~/.config/ai-standards

# 2. bootstrap: hooks globais + standards.env + propaga para agentes
~/.config/ai-standards/bin/bootstrap.sh          # macOS/Linux
# Windows: pwsh %USERPROFILE%\.config\ai-standards\bin\bootstrap.ps1

# 3. (opcional) editar hosts dos gates
$EDITOR ~/.config/ai-standards/standards.env

# O bootstrap agenda o pull automático (default: daily, 3h). Para ajustar:
~/.config/ai-standards/bin/install-schedule.sh weekly   # semanal
~/.config/ai-standards/bin/install-schedule.sh off      # remover
# Escalas: daily | weekly | hourly | <N>m | <N>h | off
```

O `bootstrap.sh`:
1. roda `sync-agents.sh` (propaga instruções para cada agente presente na máquina);
2. ativa os git hooks globais (`core.hooksPath`);
3. cria `standards.env` a partir do exemplo (se não existir);
4. instala cron/launchd/Tarefa Agendada para `update.sh` automático.

### Verificar instalação

```bash
~/.config/ai-standards/bin/doctor.sh
```

Confirma: `core.hooksPath` correto, agentes apontando para a fonte (sem drift),
ferramentas opcionais e gates configurados.

### Tabela de caminhos (referência)

| Item | macOS / Linux | Windows | Como aponta pra fonte |
|---|---|---|---|
| Fonte | `~/.config/ai-standards` | `%USERPROFILE%\.config\ai-standards` | — |
| Claude | `~/.claude/CLAUDE.md` | `%USERPROFILE%\.claude\CLAUDE.md` | `@…/AGENTS.md` (import) |
| Codex | `~/.codex/AGENTS.md` | idem | `@…/AGENTS.md` (import) |
| **Grok** | `~/.grok/AGENTS.md` | idem | **symlink** → `AGENTS.md` (Grok não expande `@`) |
| OpenCode | `~/.config/opencode/opencode.json[c]` | idem | `instructions: [fonte]` |
| Crush | `~/.config/crush/crush.json` | idem | `options.context_paths: [fonte]` |
| Gemini | `~/.gemini/GEMINI.md` | idem | `@…/AGENTS.md` (import) |
| Copilot CLI | `~/.copilot/copilot-instructions.md` | idem | `@…/AGENTS.md` (best-effort) |
| Hooks git | `core.hooksPath → <fonte>/git-hooks` | idem (Git Bash) | — |

### Servidor remoto (homeserver)

```bash
ssh owner@203.0.113.100 'git clone https://gitea.homeserver.lan/owner/ai-standards ~/.config/ai-standards && ~/.config/ai-standards/bin/bootstrap.sh'
```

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
| Gemini CLI | `@import` em `~/.gemini/GEMINI.md` | ✅ |
| Crush | `context_paths` (best-effort) | ⚠️ |
| GitHub Copilot CLI | `@import` em `~/.copilot/copilot-instructions.md` | ⚠️ |
| Cursor | User Rules é só UI; por-projeto via `.cursor/rules/` | 📄 manual |
| cagent | baseado em store; sem arquivo de instrução simples | 📄 manual |

## Máquinas

- **macbookpro** (macOS) — máquina principal de desenvolvimento.
- **homeserver** (`203.0.113.100`, Linux, usuário `owner`) — homeserver com agentes integrados ao ai-memory.

Mesma fonte, mesmo `bootstrap.sh`. Scripts são portáteis (`$HOME`, detecção de SO) e só tocam nos agentes presentes em cada máquina.
