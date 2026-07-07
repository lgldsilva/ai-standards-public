# 90 — Busca de Código Semântica (semidx)

O usuário utiliza a ferramenta **semidx** para busca semântica (vetorial) e busca por palavra-chave (FTS5) de códigos e documentos. Este guia orienta os agentes de IA sobre como indexar projetos, realizar buscas avançadas (compostas) e utilizar os recursos da ferramenta para otimizar as tarefas de engenharia.

---

## 1. Como Indexar Projetos (Indexação)

A indexação mapeia os arquivos de código, extrai chunks inteligentes baseados em quebras de escopo/linha e armazena seus dados e vetores de embedding no banco de dados.

### A. Indexação Local (Standalone SQLite)
Útil para exploração local rápida em laptops ou ambientes offline. Os dados são gravados localmente em `index.db` sem necessidade do servidor central.

```bash
# Indexação local básica do diretório atual
semidx index --local --project .

# Indexação local incluindo o histórico recente de commits do git (mensagens e diffs)
semidx index --local --project . --git

# Indexação local rápida baseada apenas em palavra-chave (sem embeddings, ideal se não houver chaves de API configuradas)
semidx index --local --keyword --project .
```

### B. Indexação Remota (Servidor Central)
Para enviar dados da máquina local para o servidor remoto central (Raspberry Pi/hospedado) para armazenamento e busca compartilhada:

```bash
# Envia arquivos locais para o servidor remoto indexá-los (o servidor faz o chunking e os embeddings)
semidx push --project .

# Envia arquivos locais pré-calculados (o cliente faz o chunking e os embeddings locais, poupando CPU do servidor)
semidx push --project . --embed-locally
```

### C. Cadastro de Repositório Git Remoto (Server-Side)
Para que o servidor remoto gerencie, clone e mantenha o repositório Git indexado automaticamente a partir da origem do Gitea/GitHub:

```bash
# Cadastra e clona o repositório diretamente no servidor remoto
semidx repo add https://gitea.homeserver.lan/owner/nome-do-repo.git
```

---

## 2. Como Realizar Pesquisas (Buscas Semânticas e Compostas)

> [!IMPORTANT]
> **Diferença de Modos (Local vs. Remoto):**
> - **Modo Remoto (Padrão quando logado):** A flag `--project <nome_do_projeto>` é **obrigatória**. O servidor remoto requer a especificação do projeto no caminho da API.
> - **Modo Local (`--local`):** A flag `--project` é opcional; com ela vazia, o semidx infere o projeto local a partir do diretório atual.

### A. Busca Semântica (Linguagem Natural)
O modelo de embeddings resolve intenções contextuais e sinônimos, localizando arquivos mesmo que não contenham as palavras exatas da query.

```bash
# Busca semântica por intenção no projeto remoto
semidx search --project golang --query "como tratar timeouts em conexões HTTP"

# Busca semântica por intenção forçando o cache local (SQLite local)
semidx search --local --project semidx --query "tratamento estruturado de erros HTTP"
```

### B. Busca por Palavra-Chave / Sintaxe FTS5 (Texto Puro)
Caso o servidor esteja sem provedor de IA ativo ou você queira buscar termos literais exatos (nomes de funções, constantes, flags), utilize o modo de palavra-chave. Ele processa múltiplos termos divididos por espaço aplicando lógica de `OR` inteligente.

```bash
# Busca por termos compostos literais no repositório remoto
semidx search --keyword --project semidx --query "HTTPError isHTTPNotFound errors.As"

# Busca por termos compostos em banco de dados local
semidx search --local --keyword --project semidx --query "XDG_CONFIG_HOME os.UserConfigDir"
```

### C. Grep Semântico (`sgrep`)
Retorna resultados formatados no formato clássico de UNIX grep (`file:line:content`), ideal para encadeamento com outros comandos no shell (pipes) ou leitura direta por scripts de IA:

```bash
# Executa busca e formata em uma linha por match
semidx sgrep --project golang --query "goroutine workers pool"
```

---

## 3. Outras Flags Úteis de Busca e Indexação

* `--top-k <N>`: Limita a quantidade de blocos retornados (default: 5). Se precisar de mais contexto técnico, aumente para 10 ou 15.
* `--json`: Retorna os resultados estruturados em JSON, ideal para leitura por scripts de automação ou processamento robusto pela IA.
* `--verbose`: Mostra logs de progresso detalhados dos arquivos indexados ou erros encontrados na varredura.
* `--max-files <N>`: Limita o número de arquivos indexados (ótimo para testes rápidos em repositórios massivos).

---

## 4. Graph-RAG: Busca Expandida por Grafo de Dependências

O `--graph` ativa a expansão por grafo de dependências. Em vez de retornar apenas
os top-K matches semânticos, o semidx segue as arestas de import/dependência
extraídas durante a indexação (Go imports, JS/TS `import`, Java `import`, Python
`from X import`, etc.) e descobre arquivos conectados que usam vocabulário
diferente.

```bash
# Expansão com profundidade padrão (2 hops)
semidx search --project myapp --query "token validation" --graph

# Expansão com profundidade customizada
semidx search --project myapp --query "HTTP routing" --graph --graph-depth 3
```

### Quando usar `--graph`

| Cenário | Sem grafo | Com `--graph` |
|---|---|---|
| Pacote A importa B, B usa vocabulário diferente | Só A encontrado | A → B descoberto via aresta |
| Explorar cadeia de chamadas (handler → service → repo) | Top results de um pacote | Cadeia completa expandida |
| Debug cross-package | grep manual nos imports | Um search expande automaticamente |

### Como funciona

1. Durante a indexação, são extraídas arestas de dependência dos imports
2. Na busca, os top-K resultados viram sementes para BFS no grafo
3. Arquivos descobertos recebem score decaído: `score_pai × 0.85^profundidade`
4. Resultados abaixo do piso (0.3) são descartados

### Performance (medida em projetos reais)

| Cenário | Tradicional | Com Graph-RAG |
|---|---|---|
| Recall (query cross-package) | 33% | 100% (+67pp) |
| Resultados (vetorial, projeto real) | 8 | 247 (30×) |
| Overhead de latência | — | +1.7% |

### Anti-padrões

- Não use `--graph` para queries simples onde os top hits já cobrem a resposta — adiciona ruído.
- Evite `--graph-depth` > 3 em projetos grandes — a explosão de hubs (`log.go`, `errors.go`) afoga resultados relevantes.
- Arestas são diretórios, não arquivos individuais — o pacote inteiro aparece, não só o arquivo chamado.

---

## 5. Diretrizes de Uso da IA
- **Sempre Prefira o `semidx` para Varredura Inicial:** Ao entrar em um projeto novo, em vez de listar diretórios de forma cega, execute um `search` semântico ou `keyword` no `semidx` para mapear os pontos críticos.
- **Resolva Erros com a Configuração Correta:** Caso receba `error: --project is required in remote mode`, lembre-se de fornecer a flag `--project` correspondente ou forçar o modo local com `--local`.
