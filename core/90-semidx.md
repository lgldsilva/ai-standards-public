# 90 — Busca de Código Semântica (semidx)

O usuário utiliza a ferramenta **semidx** para busca semântica e por palavra-chave de código e documentos. Quando disponível na máquina, utilize o `semidx` para acelerar a exploração da base de código.

## Quando usar o semidx
- **Exploração e Contexto:** Antes de ler recursivamente múltiplos diretórios (`list_dir`) ou buscar dezenas de arquivos, utilize o `semidx` para localizar onde determinado recurso ou comportamento está implementado.
- **Busca por Intenção:** Em vez de usar apenas busca de string exata (como grep/ripgrep) que pode falhar em sinônimos, use buscas baseadas em intenção semântica (ex: "onde a expiração da sessão é tratada").
- **Exemplos de Código:** Se precisar reutilizar padrões existentes em outros projetos do usuário (ex: "como tratar concorrência de teste em Go no ai-standards"), consulte o semidx.

## Comandos Úteis para o Agente de IA

### 1. Busca Semântica / Palavra-chave
> [!IMPORTANT]
> **Diferença de Modos (Local vs. Remoto):**
> - **Modo Remoto (Padrão quando logado):** A flag `--project <nome_do_projeto>` é **obrigatória**. O servidor remoto requer a especificação do projeto no caminho da API.
> - **Modo Local (`--local`):** A flag `--project` é opcional; com ela vazia, o semidx infere o projeto local a partir do diretório atual.

Para buscar no projeto atual (em modo remoto):
```bash
semidx search --project semidx --query "sua query de busca"
```
Se o projeto não estiver configurado para embeddings ou o provedor falhar, o semidx aplicará automaticamente um fallback transparente para busca de palavra-chave (FTS5/Trigram). Para forçar keyword search pura sem embeddings (remoto):
```bash
semidx search --keyword --project semidx --query "sua query"
```

### 2. Especificando Projetos
Se rodado fora do repositório ou se quiser buscar em outro projeto específico:
```bash
semidx search --project <nome_do_projeto> --query "sua query"
```
Para obter a lista de projetos conhecidos pelo backend ativo:
```bash
# Se o backend for um servidor remoto logado:
curl -k -H "Authorization: Bearer <token>" https://semidx.homeserver.lan/api/v1/projects
```

### 3. Modo Local Standalone
Caso queira rodar ou testar localmente ignorando o servidor remoto (ou sem conexão de rede):
```bash
semidx search --local --query "sua query"
```

### 4. Indexação de novos caminhos
Caso o usuário crie um novo diretório ou repositório e queira indexar no banco local de cache da máquina atual:
```bash
semidx index --local --project .
# Ou em modo keyword-only caso sem chaves de API:
semidx index --local --keyword --project .
```

## Benefícios para a IA
- **Economia de Tokens:** Redução de até 90% no envio desnecessário de arquivos inteiros no prompt de contexto.
- **Velocidade:** Respostas de busca semântica em menos de 500ms e keyword local em 0ms.
- **Privacidade e Isolamento:** Se configurado localmente (`--local` / Ollama), nenhum dado confidencial sai do ambiente do desenvolvedor.
