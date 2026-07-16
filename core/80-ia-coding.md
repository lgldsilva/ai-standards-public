# 80 — Protocolo de Codificação Assistida por IA

## 1. Recursos e APIs Indisponíveis

Ao identificar que uma biblioteca, API ou dependência não está disponível:

1. **Consulte documentação oficial** e fontes confiáveis para verificar a existência
   do recurso ou alternativas viáveis.
2. **Apresente alternativas** — nunca aplique soluções automáticas ou inventadas
   (alucinações). Descreva o problema e as opções para o usuário decidir.
3. **Obtenha aprovação prévia** antes de aplicar qualquer solução.

## 2. Checklist de Pré-Conclusão

Antes de encerrar uma tarefa de codificação, o agente DEVE:

1. **Build + testes**: rode os comandos da stack do projeto
   ([stacks/](~/.config/ai-standards/stacks)). Zero falhas.
2. **Lint + formatação**: rode o lint e formatador da stack. Zero issues no código novo.
3. **Segurança + vulnerabilidades**: rode os scanners da stack. Zero issues.
4. **⚠️ SonarQube nos arquivos alterados** (ver [60-qualidade.md](~/.config/ai-standards/core/60-qualidade.md)):
   Análise com project key de preview; **zero novas violações** nos arquivos alterados.
   **Este é o gate que mais quebra no CI — antecipe-o localmente.**

> Se o CI quebrar no gate de `new_violations > 0`, o agente **falhou na pré-conclusão** —
> nunca deveria ter feito push sem SonarQube local.

## 2b. Proibido bypass de hooks sem autorização do usuário

Os git hooks do ai-standards (`pre-commit`, `pre-push`, `commit-msg`) **não** podem ser
pulados com `AI_STANDARDS_SKIP=1` sozinho. Ver [30-git-workflow.md](~/.config/ai-standards/core/30-git-workflow.md#7-bypass-de-hooks-ai_standards_skip--só-com-autorização-humana).

**Agentes:**

1. **NUNCA** exportar `AI_STANDARDS_SKIP`, `AI_STANDARDS_ALLOW_SKIP` ou
   `AI_STANDARDS_SKIP_REASON` por iniciativa própria.
2. **NUNCA** editar `standards.env` para ligar `AI_STANDARDS_ALLOW_SKIP` sem o usuário pedir.
3. Se o hook falhar: **corrigir a falha** (PATH, testes, cobertura, rebase) ou **parar e
   perguntar** ao usuário. Não “empurrar com skip para a CI validar”.
4. Só usar o hatch se o usuário **autorizar explicitamente nesta sessão** (ex.: “pode usar
   skip com motivo X”), e ainda assim o humano precisa ter `AI_STANDARDS_ALLOW_SKIP=1` no
   `standards.env` local.
## 3. Separação de papéis: não implementar e revisar o mesmo código

Um agente que **escreve** código não pode ser o **único** a revisá-lo. A revisão
precisa ser feita por outro agente (ou turno, ou humano) que não tenha
interesse em aprovar.

Em sessões orquestradas (deepwork), isso é obrigatório — ver
[90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md). Em sessões simples, se o agente implementou,
ele **declara explicitamente** que a revisão é auto-revisão e quais riscos isso
tem (ex: "não tive revisão independente; recomendo revisão humana antes do merge").

## 4. Validar E2E antes de declarar pronto

Antes de marcar uma mudança como "pronto" ou pedir teste manual ao usuário,
**valide você mesmo, ponta a ponta**:

1. **Build**: compila o projeto (comando da stack)
2. **Testes**: suíte completa, sem filtros que pulam testes (se usar, justifique quais foram skipados)
3. **Smoke test real**: rode o binário/CLI/serviço e exercite a feature
4. Reporte o resultado fielmente — se algo falhou, diga, com a saída

"Compila" ≠ "funciona". Teste unitário passa ≠ feature entrega valor. O smoke
test E2E é a prova de que a mudança faz o que promete.

## 5. Status honesto vs wishlist

Ao reportar progresso (em PR body, progress file, ou resposta ao usuário),
distinguir:

- **✅ feito e testado**: funciona E2E, tem teste que falha sem a feature
- **⚡ implementado**: código existe e compila, mas sem validação E2E
- **📐 esboço / parcial**: stub, no-op, "deferred", plumbing sem ativação

Superestimar escopo quebra a confiança. Se uma feature é parcial, diga parcial.
Se é stub, diga stub. O usuário decide se aceita o parcial ou exige o completo.

## 6. Planos e pendências viram issues no Gitea

Sempre que uma sessão de agente produzir um **plano**, **inventário de
pendências**, **roadmap**, ou **tracking de itens não-entregues**, ele deve
ser registrado como **issue no Gitea** no repositório correspondente ao
projeto, para que possa ser retomado em sessões futuras por qualquer agente.

### Regras:
1. **Issue única por plano.** Seja conciso no título, coloque o conteúdo
   completo no body. Use markdown com seções e tabelas.
2. **Qual agente cria?** O agente que produziu o plano (ou o orquestrador,
   no caso de deepwork). Não delegar a criação da issue.
3. **Não armazenar apenas localmente.** `~/.claude/plans/`, `~/.cursor/plans/`
   e diretórios similares são **cache temporário** de sessão, não
   armazenamento permanente. Se o conteúdo é útil para continuidade futura,
   ele vai para o Gitea.
4. **Issue é o source of truth.** Se uma issue existe, ela substitui
   qualquer plano local sobre o mesmo tópico. O agente consulta as issues
   abertas do projeto para saber o que está pendente.
5. **Link no body.** Se o plano foi gerado por outro agente (ex: Cursor),
   mencione a origem no body (`Plano original: ~/.cursor/plans/...`).
6. **Atualizar ao concluir.** Quando uma issue é concluída (itens entregues),
   fechar a issue no Gitea.

### API para criar issues
```bash
GT=$(printf "host=gitea.homeserver.lan\n" | git credential-store get | sed -n 's/^password=//p')
curl -sk -H "Authorization: token $GT" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD" \
  "https://gitea.homeserver.lan/api/v1/repos/owner/<REPO>/issues"
```

### Exceções
- Planos estritamente descartáveis (ex: análise única sem pendências) não
  precisam de issue.
- Planos sobre infraestrutura do homelab (que não tem repo dedicado) vão
  para o repositório `owner/private-infra`.

## 7. Todo bug fix vem com teste de regressão

Já coberto em [50-testes.md](~/.config/ai-standards/core/50-testes.md#regra-do-bug) — mas reforçado
aqui: **nunca** corrija um bug sem antes ter um teste que falha (vermelho) que
evidencie o defeito. O teste fica na suíte como guarda permanente.

Aplica-se também a fixes feitos durante auditoria pós-merge: o fix sem teste
de regressão é dívida — o bug pode voltar silenciosamente.
