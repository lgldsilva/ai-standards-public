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
   ([stacks/](../stacks/)). Zero falhas.
2. **Lint + formatação**: rode o lint e formatador da stack. Zero issues no código novo.
3. **Segurança + vulnerabilidades**: rode os scanners da stack. Zero issues.
4. **⚠️ SonarQube nos arquivos alterados** (ver [60-qualidade.md](./60-qualidade.md)):
   Análise com project key de preview; **zero novas violações** nos arquivos alterados.
   **Este é o gate que mais quebra no CI — antecipe-o localmente.**

> Se o CI quebrar no gate de `new_violations > 0`, o agente **falhou na pré-conclusão** —
> nunca deveria ter feito push sem SonarQube local.
