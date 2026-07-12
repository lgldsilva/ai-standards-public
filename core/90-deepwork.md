# 90 — Deepwork (orquestração de sessões pesadas)

Regras para workflows de orquestração (deepwork, grill, etc.) onde um
**scheduler** delega trabalho a especialistas (`@fixer`, `@designer`,
`@tester`, `@code-review`, `@oracle`). Aplica-se a sessões multi-fase,
refators arriscados, e qualquer trabalho onde o orquestrador não é o
implementador direto.

## Princípio central: o orquestrador não implementa

O orquestrador **planeja, delega, revisa, e decide** se uma fase está pronta.
**Quem implementa é um especialista.** Quem revisa é **outro** especialista.
O orquestrador nunca faz dois papéis no mesmo ciclo.

| Orquestrador | Especialista |
|---|---|
| Define **o quê** e **por quê** (spec de comportamento) | Decide **como** implementar |
| Especifica contratos (interfaces, comportamento, smoke test) | Escreve o código |
| Roda smoke test E2E e revisa o diff | Escreve testes unitários |
| Decide se a fase está pronta | Corrige baseado na revisão |

**Violação típica:** o orquestrador escreve código no prompt do fixer
(micro-gerenciamento) e depois revisa o que ele mesmo ditou — review vira
rubrica, não auditoria.

## Spec de comportamento, não de implementação

O prompt de delegação descreve **comportamento esperado + contratos +
critério de aceitação + smoke test**. NÃO inclui código específico.

```
## Spec: <feature>

Comportamento esperado: <o que deve acontecer, em prosa>
Contratos: <input/output, interfaces, NON-GOALS>
Smoke test: <comando que exercita a feature>
Critérios de aceitação:
1. <mensurável>
2. <mensurável>
```

O especialista decide a estrutura de dados, o algoritmo, os nomes. O
orquestrador verifica se atende aos critérios — não se seguiu instruções
linha-a-linha.

## As 5 regras

### Regra 1 — Toda fase termina com smoke test E2E

Antes de marcar como completa, a fase é exercitada com o **binário real**
(ou CLI/MCP/HTTP), não só `go build && go test`.

O smoke test é definido na spec **antes** da implementação começar.

### Regra 2 — Nenhuma fase é marcada como completa sem revisão independente do diff

DEPOIS da implementação, o diff real é revisado por um agente que **não**
implementou a fase. O orquestrador só avança após veredito **GO** ou
**GO-WITH-FIX com fixes aplicados**.

O orquestrador **não pode** aprovar diff que ele mesmo specou e um fixer seu
executou — é parte interessada, não auditor.

### Regra 3 — Status honesto (3 níveis)

O progress file usa:

| Status | Significado | Critério |
|---|---|---|
| ✅ testado | Funciona E2E + revisão passou | Smoke test + revisão independente |
| ⚡ implementado | Compila, mas sem smoke E2E nem revisão | `go build` passou |
| 📐 esboço | Stub, no-op, "deferred", skeleton | Só tipos/interfaces, sem comportamento |

`SearchMulti` sem RRF → `📐 esboço (sem RRF, deferred)`, não `✅`.

### Regra 4 — Cross-cutting review antes do merge

Rastrear UM fluxo completo que cruze todos os pacotes tocados:

```
[input] → CLI/MCP → tool dispatch → execução → formatação → [output]
```

Pega bugs que cruzam pacotes (ex: prefixo `\x00` que o search adicionou mas
o MCP nunca limpou — cada pacote certo isolado, integração quebrada).

### Regra 5 — Decisões de revisão viram tracking explícito

Toda decisão do `@oracle`/`@code-review` que diz "faça X, não Y" é registrada
num arquivo de tracking e verificada antes de fechar a fase.

Se o tracking mostra decisão não cumprida, a fase não fecha.

## Fluxo revisado

```
1. Plano (orquestrador)
2. @oracle review do plano → ajustes
3. Para cada fase:
   a. Spec: comportamento + contratos + smoke test (orquestrador)
   b. Implementação (@fixer — decide o COMO)
   c. Smoke test E2E contra binário real (orquestrador RODA)
   d. Revisão independente do diff (@code-review / @oracle)
   e. Verificar decisões contra tracking (Regra 5)
   f. Corrigir se necessário (volta a b ou d)
   g. Só então: próxima fase
4. Cross-cutting flow test (Regra 4)
5. Atualizar status honesto (Regra 3)
6. Merge (squash se houver binários/cleanup — ver abaixo)
```

## Regras adicionais (gaps identificados em auditoria)

### Squash-merge quando há binários ou cleanup

Branches com commits de binário grande ou cleanup (ex: `git rm --cached`)
usam **squash-merge** — merge normal carrega os blobs para a `main`
permanentemente.

### Validação pré-merge sem `-short`

A suíte completa de validação antes do merge usa `go test -race -shuffle=on
./...` **sem `-short`**. `-short` pula testes importantes (ex: watcher,
testcontainers). Se `-short` for usado, listar explicitamente quais testes
foram skipados e por quê.

### Probe real, não só registro

Toda tool/superfície nova é exercitada via **chamada real** (CLI, JSON-RPC,
HTTP), não só listada no `tools/list`. Harness que só verifica registro é
insuficiente.

### Comentários `// deferred` / `// TODO` exigem tracking

Código com `// deferred`, `// TODO`, `// hook for future`, `// placeholder`
sem entrada correspondente no progress file é **dívida invisível**. Toda
marcação dessas precisa de linha no progress file com status 📐.

### Coverage de pacote novo ANTES do merge

Pacote novo (`internal/<novo>/`) deve bater **≥90% de cobertura antes do
merge**, não depois na main. O gate do Sonar pega na main, mas isso é tarde.

### Timeout explícito em toda operação de rede/DB

Toda syscall de rede ou banco tem **timeout via context** (ex: 5s para status,
30s para index). Comandos CLI que tocam backend sem timeout configurado
travam a UX (caso real: `repo info` travou 60s sem Postgres).

### `git ls-files` check antes de commitar

Antes de commitar, verificar binários acidentais:

```bash
git ls-files | xargs -I{} sh -c 'test -f "{}" && sz=$(wc -c < "{}") && [ "$sz" -gt 1048576 ] && file --mime "{}" | grep -qv "text/" && echo "BINARY: {} ($sz bytes)"' 2>/dev/null
```

Binários >1MB que não sejam assets declarados (imagens, fontes) são
suspeitos de commit acidental.

### PR body reflete o progress file

Se o progress file diz `📐 esboço`, o PR body **não** diz `✅`. O PR body é
espelho honesto do status real — superestimar escopo quebra a confiança na
revisão.

### Dead code check: "esta função é chamada em produção?"

Antes de fechar uma fase, verificar se funções/types criados são realmente
chamados em caminhos de produção (não só em testes). Dead code em produção
(`NewChatRAGBackend`, `ToolResult` sem uso) é sintoma de feature meio-feita.

```bash
# Go: listar funções exported nunca referenciadas fora de _test.go
grep -rn 'func New\|func (' --include='*.go' | grep -v '_test.go'
```

Revisão manual: cada função exportada nova tem pelo menos um caller de produção.

### Não shippar stubs inertes

Se uma função é **chamada** mas faz **nada** (ex: `applyQueryRouting` com
switch vazio só de comentários), ela é uma armadilha — parece funcional mas
não entrega. Duas opções honestas:

1. **Implementar** o comportamento (mesmo que mínimo)
2. **Remover** a chamada e marcar a feature como `📐 esboço` no progress

Shippar stub inerte = pior que não ter a função (dá falsa confiança).

### Verify CI pegou o push

Após `git push`, não assumir que o CI rodou. Verificar em até 5 min:

```bash
# Se status volta vazio/"?" após 5 min, o runner pode estar offline
git ls-remote origin refs/heads/<branch>   # confirma que o push chegou
# + checar status do CI via API ou UI
```

Push sem confirmação de CI = merge às cegas.

### Auditar dívida antes do merge

Antes de merge, scan de dívida técnica invisível:

```bash
grep -rn '// TODO\|// FIXME\|// deferred\|// HACK\|// placeholder\|// no-op' \
  --include='*.go' | grep -v '_test.go' | grep -v vendor/
```

Cada ocorrência precisa de entrada no progress file com status 📐 e plano.
Dívida sem tracking é dívida invisível que vira bug em produção.

### Limite de paralelismo por pacote

Não lançar mais de **2-3 fixers em paralelo** no mesmo pacote ou com
overlapping de arquivos — causa merge conflicts e race conditions no
filesystem. Paralelismo real é entre pacotes disjuntos, não dentro do mesmo.
