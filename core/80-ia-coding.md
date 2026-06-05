# 80 — Protocolo de Codificação Assistida por IA

Diretrizes para atuação de agentes de inteligência artificial no desenvolvimento e manutenção de código.

## 1. Tratamento de Recursos e APIs Indisponíveis

Ao identificar que uma biblioteca, API, dependência ou recurso necessário não está disponível, ou que um determinado recurso não existe na versão atualmente utilizada no projeto:

1. **Consulta à Documentação**: O agente deve realizar buscas na documentação oficial e fontes confiáveis para verificar a existência do recurso, alternativas viáveis ou diferenças de versão.
2. **Apresentação de Alternativas**: O agente **não deve** aplicar soluções automáticas ou inventadas (alucinações). Em vez disso, deve obrigatoriamente descrever o problema e apresentar as alternativas encontradas para o usuário, permitindo que este decida a abordagem a ser seguida.
3. **Aprovação prévia**: A aplicação da solução sugerida só deve ocorrer após o consentimento/validação do usuário.
