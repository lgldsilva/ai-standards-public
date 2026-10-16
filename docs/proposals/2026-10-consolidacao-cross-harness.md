# Propostas de consolidação cross-harness (2026-10)

Fonte: mineração de 1.903 sessões (fev→out/2026) de 13 harnesses em 2 hosts
(homeserver + macbookpro), via extratores em
`~/.zcode/workspace/default/session-mining/` + workflow de 20 mineradores.
397 candidatos brutos → curadoria. O padrão completo já foi consolidado como
páginas de perfil no ai-memory (`profile/<categoria>/<slug>.md`); esta doc
propõe o que merece virar **regra canônica no ai-standards** (fonte que ganha
do perfil).

## Propostas novas de regra

| # | Regra | Arquivo alvo sugerido | Evidência (harness, data) |
|---|---|---|---|
| 1 | **Nunca adicionar `Co-Authored-By`/créditos de IA** em commits/PRs; mensagem descreve só o trabalho. Pedida explicitamente "de forma global" em 2026-04-23. | `core/30-git-workflow.md` | claude-history 2026-04-23; reescrita de histórico em publi open-source remove esses trailers |
| 2 | **Commit/push/PR só depois das 18h** (janela 18h–23h), salvo autorização explícita; de dia, deploy/testes locais. 4 ocorrências independentes. | `core/30-git-workflow.md` | pi 2026-08-03; claude 2026-08-17/19; macbookpro 2026-08-10 |
| 3 | **Proibido `#nosec`/supressões de linter para calar Sonar/gosec** — resolver causa raiz; supressão pontual só com justificativa documentada. | `core/60-qualidade.md` | zcode 2026-08-14/16; corp-platform removeu NOSONAR 2026-10-07 |
| 4 | **TZ `America/Sao_Paulo` explícito** em crons/timers/containers do homelab. | `core/00-perfil.md` (seção infra) | claude 2026-04-24, 2026-06-10 |
| 5 | **Limites de CPU/RAM obrigatórios em todo container**, auditoria periódica dos sem limite. | `core/70-patterns.md` ou perfil homelab | claude-history 2026-06-29, 2026-07-01 |
| 6 | **Pipelines CI/CD uniformes** entre projetos (jackui = referência); segredos compartilhados no Gitea global; release automática na main. | `core/60-qualidade.md` | claude-history 2026-07-02/03; codex 2026-07-28 |
| 7 | **Executar sem pedir confirmação repetida** quando o caminho está definido; **nunca chutar API** — consultar docs oficiais. | `core/80-ia-coding.md` | claude 2026-05-25; claude 2026-05-29 |
| 8 | **Handoff cross-harness ao fim de sessão** (arquivo MD canônico + prompt de continuação); quem retoma audita sem reverter trabalho alheio. | `core/80-ia-coding.md` ou `core/90-deepwork.md` | claude-history 2026-10-05/08/14 |
| 9 | **Orquestração com subagentes + revisão adversarial** (revisor independente read-only itera até zerar apontamentos) antes de entregar. | `core/80-ia-coding.md` | claude 2026-10-09; codex 2026-08-10/11/20 |
| 10 | **OPSEC em comunicação pública**: omitir topologia/erros locais em PRs/issues de terceiros; repos migrados ao GitHub = público, Gitea/local = privado. | `core/30-git-workflow.md` + `core/80-ia-coding.md` | codex 2026-07-27; pi 2026-09-28 |

## Reforços em regras existentes

- `testing-standards` / pirâmide: **cobertura ≥90% é piso, nunca por exclusão de código**; sem testes que escondem erros ("testes burros", try/catch mascarador, `assertDoesNotThrow` gratuito, `teardown || true`). Evidência: claude-history 2026-04-20/05-31; pi 2026-07-23, 2026-08-12.
- `git-no-direct-main-commits` já cobre fluxo; complementar com a política de merge: sanção global "merge-after-gates-pass" (2026-08-11) vale para PRs de rotina; PRs sensíveis pedem autorização específica. Evidência: pi 2026-08-11 vs claude-history 2026-10.

## Já consolidado somente no ai-memory (não requer regra)

34 páginas de perfil novas/atualizadas (`profile/**`): credenciais do homelab
(`~/homelab/credentials.md` + fallback chain), domínio
`*.example.com`, topologia de remotes Git, HDD USB externo,
reboot semanal, Ollama 12GB/128k, MCPs padrão desativados, ai-jail `aij-*`,
scripts versionados, GitOps, planos canônicos retomáveis, Telegram para jobs
longos, inglês no código/i18n na UI, mapeamento-homeserver como SSOT, convenção
`/portainer/Files/AppData/Config`, NPM via API, correções persistentes de
container, credencial admin compartilhada, comentar-config-com-nota, e decisões
de projeto (20 páginas: homelab/vpn-gateway/jackui/corp-platform/outlook/
immich/llm-benchmark/server-ops-mcp/investments/rafaella/semidx/oracle).

## Como aplicar

Cada proposta #1–#10: copiar o texto da página correspondente no ai-memory
(`memory_read_page`) para o arquivo alvo, no estilo das regras existentes
(imperativo + rationale curto). Após merge na main, `bin/sync-agents.sh`
distribui para todos os harnesses/máquinas.
