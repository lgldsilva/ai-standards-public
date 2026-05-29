# INSTALL — Reaplicar o ai-standards em outra máquina

A fonte da verdade é o repositório Git (no Gitea). Em qualquer máquina nova, o fluxo é:
**clonar → bootstrap → (opcional) instalar ferramentas de tokens → manter via update**.

O repositório é portátil: scripts usam o diretório home da máquina e detectam o SO.
**Pré-requisito comum:** `git`. Os hooks são shell POSIX — em Windows rodam via Git Bash
(incluso no [Git for Windows](https://git-scm.com/download/win)).

---

## macOS / Linux

```bash
# 1. clonar a fonte (ajuste a URL do seu Gitea)
git clone https://gitea.homeserver.lan/<namespace>/ai-standards ~/.config/ai-standards

# 2. bootstrap: hooks globais + standards.env + propaga para os agentes
~/.config/ai-standards/bin/bootstrap.sh

# 3. (opcional) editar hosts dos gates
$EDITOR ~/.config/ai-standards/standards.env

# O bootstrap JÁ agenda o pull (default: daily, 3h). Para ajustar/remover:
~/.config/ai-standards/bin/install-schedule.sh weekly   # semanal
~/.config/ai-standards/bin/install-schedule.sh 6h       # a cada 6h
~/.config/ai-standards/bin/install-schedule.sh off      # remover
# (escalas: daily | weekly | hourly | <N>m | <N>h | off · hora via AIS_SCHEDULE_HOUR)
```

Dependências recomendadas: `jq` (edição segura de `opencode.json`/`crush.json`).
Sem `jq`, esses dois agentes caem para instrução manual; o resto funciona normal.

### homeserver (a partir do macbookpro, via SSH)
```bash
ssh owner@203.0.113.100 'git clone https://gitea.homeserver.lan/<namespace>/ai-standards ~/.config/ai-standards && ~/.config/ai-standards/bin/bootstrap.sh'
```

---

## Windows (PowerShell 5.1+ / PowerShell 7)

```powershell
# 1. clonar a fonte
git clone https://gitea.homeserver.lan/<namespace>/ai-standards "$env:USERPROFILE\.config\ai-standards"

# 2. bootstrap (hooks globais via Git Bash + propaga para os agentes)
pwsh "$env:USERPROFILE\.config\ai-standards\bin\bootstrap.ps1"

# 3. (opcional) editar hosts dos gates
notepad "$env:USERPROFILE\.config\ai-standards\standards.env"

# O bootstrap JÁ cria a Tarefa Agendada 'ai-standards-update' (default: daily, 3h).
# Para ajustar a escala ou remover:
pwsh "$env:USERPROFILE\.config\ai-standards\bin\install-schedule.ps1" weekly   # semanal
pwsh "$env:USERPROFILE\.config\ai-standards\bin\install-schedule.ps1" 6h       # a cada 6h
pwsh "$env:USERPROFILE\.config\ai-standards\bin\install-schedule.ps1" off      # remover
```

> ⚠️ **Git Bash obrigatório no Windows** para os git hooks executarem. Vem com o Git for Windows.
> Se `git` foi instalado sem o Bash, reinstale marcando essa opção.

---

## Verificar a instalação (qualquer SO)

```bash
# macOS/Linux
~/.config/ai-standards/bin/doctor.sh
```
```powershell
# Windows
pwsh "$env:USERPROFILE\.config\ai-standards\bin\sync-agents.ps1" -Check
```

O `doctor` confirma: `core.hooksPath` correto, agentes apontando para a fonte (sem drift),
ferramentas opcionais presentes e gates configurados.

---

## Ferramentas opcionais de economia de tokens (todas multiplataforma, exceto onde indicado)

Veja [core/20-tokens.md](./core/20-tokens.md). Resumo dos instaladores:

```bash
# caveman (macOS/Linux/WSL/Git Bash)
curl -fsSL https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.sh | bash
# RTK — github.com/rtk-ai/rtk (suporte Windows incerto)
```
```powershell
# caveman (Windows)
irm https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.ps1 | iex
```

---

## Atualizar os padrões (fluxo GitOps)

1. Edite os arquivos **no repositório** (nunca as cópias geradas nos agentes).
2. `git add . && git commit && git push`.
3. Em cada máquina: `bin/update.sh` (ou `bin/update.ps1`) — ou deixe o cron/Tarefa fazer.

---

## Tabela de caminhos por SO (referência)

| Item | macOS/Linux | Windows |
|---|---|---|
| Fonte | `~/.config/ai-standards` | `%USERPROFILE%\.config\ai-standards` |
| Claude | `~/.claude/CLAUDE.md` | `%USERPROFILE%\.claude\CLAUDE.md` |
| Codex | `~/.codex/AGENTS.md` | `%USERPROFILE%\.codex\AGENTS.md` |
| Gemini | `~/.gemini/GEMINI.md` | `%USERPROFILE%\.gemini\GEMINI.md` |
| opencode | `~/.config/opencode/opencode.json[c]` | `%USERPROFILE%\.config\opencode\opencode.json` |
| Hooks git | `core.hooksPath → <fonte>/git-hooks` (global, igual nos dois) | idem (executados via Git Bash) |
