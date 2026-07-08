# 80 — Protocolo de Codificação Assistida por IA

Diretrizes para atuação de agentes de inteligência artificial no desenvolvimento e manutenção de código.

## 1. Tratamento de Recursos e APIs Indisponíveis

Ao identificar que uma biblioteca, API, dependência ou recurso necessário não está disponível, ou que um determinado recurso não existe na versão atualmente utilizada no projeto:

1. **Consulta à Documentação**: O agente deve realizar buscas na documentação oficial e fontes confiáveis para verificar a existência do recurso, alternativas viáveis ou diferenças de versão.
2. **Apresentação de Alternativas**: O agente **não deve** aplicar soluções automáticas ou inventadas (alucinações). Em vez disso, deve obrigatoriamente descrever o problema e apresentar as alternativas encontradas para o usuário, permitindo que este decida a abordagem a ser seguida.
3. **Aprovação prévia**: A aplicação da solução sugerida só deve ocorrer após o consentimento/validação do usuário.

## 2. Checklist de Pré-Conclusão (antes de declarar "pronto")

Antes de encerrar uma tarefa de codificação, o agente DEVE:

1. **Build + testes**: `go build ./... && go test -race -shuffle=on ./...` — zero falhas.
2. **Formatação**: `gofmt -l .` limpo nos arquivos do projeto (ignorar `.slim/worktrees/`).
3. **Lint no código novo**: `golangci-lint --new-from-rev=origin/main ./...` — zero issues.
4. **Segurança**: `gosec -quiet ./...` — zero issues (com `#nosec` justificado onde aplicável).
5. **Vulnerabilidades**: `govulncheck ./...` — zero vulnerabilidades no código do projeto.
6. **⚠️ SonarQube nos arquivos alterados** (ver [60-qualidade.md](./60-qualidade.md#️-pré-requisito-obrigatório-sonarqube-no-código-alterado)):
   Rodar análise com project key de preview e garantir **zero novas violações** nos arquivos
   alterados. Corrigir qualquer apontamento antes de considerar o trabalho concluído.
   **Este é o gate que mais quebra no CI — antecipe-o localmente.**

> A regra é: se o agente não rodou o SonarQube e o CI quebrou no gate `new_violations > 0`,
> o agente **falhou na etapa de pré-conclusão** — nunca deveria ter feito push sem verificar.
