# Propostas de consolidação cross-harness (2026-10)

Fonte: mineração de 1.903 sessões (fev→out/2026) de 13 harnesses em 2 hosts
(homeserver + macbookpro), via extratores em
`~/.zcode/workspace/default/session-mining/` + workflow de 20 mineradores.
397 candidatos brutos → curadoria → **revisão adversarial independente
(GLM-5.3, 5 revisores)** cujos apontamentos já estão incorporados abaixo.

O padrão completo foi consolidado como páginas de perfil no ai-memory
(`profile/<categoria>/<slug>.md`: **31 páginas novas + 3 atualizadas**, mais
20 páginas de decisão/gotcha/procedimento em projetos individuais). Esta doc
propõe o que merece virar **regra canônica no ai-standards** (fonte que ganha
do perfil). Ao portar, **traduzir para inglês** (core é `Language: English`),
no estilo das regras existentes (imperativo + rationale curto).

## Regras candidatas (após revisão)

| # | Regra | Arquivo alvo | Observações da revisão (incorporadas) |
|---|---|---|---|
| 1 | **Nunca adicionar `Co-Authored-By`/créditos de IA** em commits/PRs. Pedida "de forma global" em 2026-04-23. | `core/30-git-workflow.md` | Sem objeções. |
| 2 | **Commit/push/PR do agente só depois das 18h (TZ America/Sao_Paulo)**, salvo autorização explícita ou emergência (CVE alto, main quebrada — mesmo regime auditável de skip). | `core/30-git-workflow.md` | Revisão: (a) declarar fuso (alinhar com #4); (b) exceção de emergência explícita; (c) vale para ações **iniciadas pelo agente** — automação de CI e merges já sancionados não ficam bloqueados; (d) sem limite superior de janela (o "23h" não existe no corpus); e resolver aqui a tensão com merge-after-gates: PR verde fora da janela pode ser mergeado se o merge for sancionado, senão espera. |
| 3 | **Supressão de linter (`#nosec`/gosec/NOSONAR) só com justificativa pontual documentada.** | reforço em `core/60-qualidade.md` (seção SonarQube, citando 40-engenharia) | Revisão: NÃO criar regra nova — "supressão só com justificativa" já existe (40-engenharia §, 60-qualidade §); o delta é nomear `#nosec`/gosec explicitamente. Um único ponto canônico. |
| 4 | **TZ `America/Sao_Paulo` explícito** em crons/timers/containers. | `core/00-perfil.md` (seção Infrastructure) | Sem objeções. |
| 5 | **Limites de CPU/RAM obrigatórios em todo container** + auditoria periódica. | `core/00-perfil.md` (Infrastructure) — NÃO `70-patterns.md` (é apêndice "vocabulary, not obligation") | Revisão: declarar relação com a página de perfil `profile/architecture/docker-resource-limits.md` (perfil = default injetado; core = regra canônica). |
| 6 | **Pipelines CI/CD uniformes entre projetos**; segredos compartilhados no Gitea global; release automática na main. | reforço em `core/60-qualidade.md`, referenciando o skill `homelab-cicd` | Revisão: NÃO fixar nome de repo de referência no core (jackui vs updash conflitam) — a referência canônica fica no skill, que é mais fácil de atualizar. |
| 7 | **Executar sem reconfirmar** quando o caminho está definido e a ação é reversível. | parágrafo de reforço em `core/80-ia-coding.md` | Revisão: não é regra nova — "consultar docs, não inventar" já é §1 de 80-ia-coding; o novo é só "reversível + caminho definido → executar sem reconfirmar". |
| 8 | **Handoff ao fim de sessão com trabalho inacabado**: `memory_handoff_begin` é o canônico; arquivo MD + prompt de continuação é **fallback** para continuação cross-harness sem MCP. Quem retoma audita sem reverter trabalho alheio (esta parte é a regra nova de fato). | `core/10-memoria.md` (fallback) + `core/80-ia-coding.md` (auditar-retomada) | Revisão: não criar segundo mecanismo paralelo; limitar a sessões com trabalho inacabado (hooks já capturam sessões rotineiras). |
| 9 | **Revisão adversarial**: meta de zerar apontamentos com revisor independente read-only; veredito permanece GO/GO-WITH-FIX com fixes aplicadas; escala por tipo de sessão (obrigatório em deepwork, self-review declarado em sessão simples). | fundir em `core/90-deepwork.md` (Rule 2) | Revisão: "itera até zerar" como regra universal em 80 conflitaria com GO-WITH-FIX e pesaria sessões triviais — meta em deepwork, não regra universal. |
| 10 | **OPSEC em comunicação pública**: omitir topologia/erros locais em PRs/issues de terceiros; GitHub migrado = público, Gitea/local = privado. | `core/30-git-workflow.md` + `core/80-ia-coding.md` | Sem objeções. |

## Reforços em regras existentes (revisados)

- **testing-standards / 50-testes**: entrar com a lista de anti-padrões ("testes burros", try/catch mascarador, `assertDoesNotThrow` gratuito, `teardown || true`, snapshot sem ler a implementação). Redação da cobertura: "nunca atingir o piso excluindo código **para mascarar falta de teste**; exclusões de escopo por stack documentadas (50-testes §Minimum coverage, ex.: COVER_PKGS em Go) permanecem válidas" — a redação anterior ("nunca por exclusão") contradizia a prática sancionada de exclusões de escopo.
- **git-no-direct-main-commits**: complementar com política de merge — sanção global "merge-after-gates-pass" (2026-08-11) para PRs de rotina; PRs sensíveis pedem autorização específica.

## Já consolidado somente no ai-memory (não requer regra)

31 páginas de perfil novas + 3 atualizadas (`profile/**`: credenciais do
homelab, domínio `*.example.com`, topologia de remotes, HDD USB,
reboot semanal, Ollama, MCPs padrão, ai-jail `aij-*`, scripts versionados,
GitOps, planos canônicos, Telegram p/ jobs longos, inglês no código/i18n,
mapeamento-homeserver SSOT, convenção `/portainer/Files/AppData/Config`, NPM
via API, correções persistentes de container, builds nos workers ARM, etc.) e
20 páginas de decisão/gotcha/procedimento em projetos (private-infra,
vpn-gateway, jackui, owner-corp-platform, owner-outlook-organizer,
immich-classifier, llm-benchmark, server-ops-mcp, investments,
rafaella-tribute, semidx, owner-oracle-instances).

## Backlog da revisão GLM-5.3 (fora do escopo deste doc)

- 5 páginas profile-harvest antigas com conteúdo de projeto único
  (`always-copy-realized-in-snapshots`, `prefer-idtype-immutableid...`,
  `to-prevent-user-enumeration...`, `when-the-agy-agent-gateway...`,
  `when-displaying-a-user-s-display-name...`) → mover para o projeto de origem.
- 2 páginas-fragmento sem objeto (`always-load-into-the-system-prompt`,
  `do-not-use-a-flat-structure`) → reescrever ou remover.
- Conflitos adjudicados (vigora o mais recente, anotar supersessão): Gitea no
  homeserver (não oracle-desktop); OpenCode v2 ativo (não v1); CachyOS (não
  Linux host); pi-subagents nativo sincronizado (não remover no Mac); statusline
  de barras rejeitada no pi; URLs `*.homeserver.lan` antigas em páginas de
  projeto.

## Como aplicar

Cada proposta: portar o texto da página correspondente no ai-memory
(`memory_read_page`) **traduzido para inglês** para o arquivo alvo, no estilo
das regras existentes. Após merge na main, `bin/sync-agents.sh` distribui para
todos os harnesses/máquinas.

## Nota de status (2026-11-19)

Branch rebased sobre a main pós-#130/#133 ao ser resgatado pela issue #123.
Estado das propostas na main de 2026-11-19:

- **Nenhuma das 10 regras foi canonicalizada no `core/` até aqui.** R3 já
  existia em `core/40-engenharia.md` (justificativa obrigatória; o delta é só
  nomear `#nosec`/gosec). R9 tem sobreposição parcial com `ref/deepwork.md`
  (independent review por fase); o meta GO/GO-WITH-FIX escalando por tipo de
  sessão segue em aberto.
- **Alvo da R9 mudou**: `core/90-deepwork.md` não existe mais; deepwork hoje
  vive em `ref/deepwork.md` (#130 cortou o contexto sempre carregado).
- Os itens "Já consolidado somente no ai-memory" e o backlog da revisão
  permanecem como registro histórico do levantamento de 2026-10.
