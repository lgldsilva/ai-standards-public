# 20 — Ferramentas de Economia de Tokens (opcionais)

> ⚠️ **TODAS OPCIONAIS / CONDICIONAIS.** São ferramentas externas que **podem ou não estar
> instaladas** em cada máquina. Trate cada uma como *enhancement*: se o comando não existir
> nesta máquina, **ignore a seção correspondente** e use os comandos normais.
> **Nenhum script ou regra deste repositório depende delas.**
>
> Verifique a presença antes de usar: `command -v rtk` · `command -v caveman`.

---

## RTK (Rust Token Killer)

Proxy CLI de economia de tokens (60–90% em operações de dev). Projeto open-source:
**https://github.com/rtk-ai/rtk** (instale a partir daí; siga o README do projeto).
⚠️ Suporte a **Windows incerto** — pode funcionar só em macOS/Linux. Se não instalar no
Windows, simplesmente opere sem ele.

Quando disponível, os comandos comuns são reescritos automaticamente pelo hook do agente
(ex.: `git status` → `rtk git status`), com **0 tokens de overhead** — transparente.

### Meta-comandos (use `rtk` diretamente)
```bash
rtk gain              # Analytics de economia de tokens
rtk gain --history    # Histórico de uso com economia
rtk discover          # Oportunidades perdidas no histórico do agente
rtk proxy <cmd>       # Executa comando bruto sem filtragem (debug)
```

### Verificação
```bash
command -v rtk && rtk --version    # se ausente, ignore o RTK nesta máquina
rtk gain                            # deve funcionar (não "command not found")
```
⚠️ **Colisão de nome:** se `rtk gain` falhar, pode ser o `reachingforthejack/rtk`
(Rust Type Kit) instalado no lugar.

### Uso via hook
Quando instalado, os comandos comuns são reescritos pelo hook do Claude Code
(`rtk hook claude` em `PreToolUse`/`Bash`). Não invoque `rtk <cmd>` manualmente.

---

## caveman

Comprime os tokens de **saída** do agente em ~65% mandando-o "falar como homem das cavernas"
(fragmentos, sem palavras de preenchimento, substância acima de verbosidade) — sem perder
precisão técnica. Open-source: **https://github.com/juliusbrussee/caveman** · requer Node ≥ 18.
Integra com Claude Code, Codex, Gemini, Cursor e +30 agentes via slash commands.
✅ Suporta **Windows, macOS e Linux** (instaladores dedicados).

### Instalação
```bash
# macOS / Linux / WSL / Git Bash
curl -fsSL https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.sh | bash
# Windows (PowerShell 5.1+)
irm https://raw.githubusercontent.com/JuliusBrussee/caveman/main/install.ps1 | iex
```

### Comandos (slash commands no agente)
| Comando | O que faz |
|---|---|
| `/caveman [lite\|full\|ultra\|wenyan]` | Ativa compressão no nível escolhido |
| `/caveman-commit` | Gera commit conventional terso (≤ 50 caracteres) |
| `/caveman-review` | Comentários de PR em uma linha, com correção específica |
| `/caveman-stats` | Uso de tokens da sessão + economia acumulada |
| `/caveman-compress <arquivo>` | Reescreve arquivo de memória em "caveman-speak" |

> Opcional. Se não estiver instalado nesta máquina, os slash commands `/caveman*` não
> existirão — basta operar normalmente.
