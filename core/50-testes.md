# 50 — Testes

Toda lógica de negócio precisa de testes. Os comandos concretos por linguagem estão nos
apêndices de [stacks/](../stacks/).

## Pirâmide de testes
```
        ╱ E2E ╲          poucos, caros, fluxo real ponta a ponta
      ╱─────────╲
    ╱ Integração  ╲      módulos reais juntos (DB, HTTP, fila)
  ╱─────────────────╲
 ╱   Unitários (base) ╲  muitos, rápidos, isolados
```
- **Unitários:** rápidos, sem I/O, isolam uma unidade. A maior parte da suíte.
- **Integração:** componentes reais conversando (banco em container, HTTP real, etc.).
- **E2E:** o sistema como o usuário o vê. Poucos, cobrindo os caminhos críticos.

## Tipos obrigatórios para lógica de negócio
- **Mutação (mutation testing):** introduz defeitos no código e exige que os testes os peguem.
  Mede a *qualidade* dos testes, não só a cobertura. Meta de mutation score acordada por projeto.
- **Property-based (PBT):** valida propriedades sobre entradas geradas aleatoriamente
  (invariantes, idempotência, round-trip serialização) em vez de só exemplos pontuais.

## Cobertura mínima
- **≥ 90%** de cobertura de **linha e branch** (configurável via `COVERAGE_MIN`, default 90).
- Cobertura é piso, não meta — 100% de cobertura com testes fracos ainda falha em mutação.
- O `pre-push` verifica a cobertura e **bloqueia** abaixo do mínimo (degrada com aviso se a ferramenta não estiver disponível).

## Regra do bug: teste de regressão **antes** da correção (obrigatória)
Todo bug encontrado **exige**, nesta ordem:
1. **Escrever um teste que reproduz o bug** e que **falha** no código atual (vermelho). Isso
   *prova* que o bug existe e que o teste o detecta.
2. **Só então** corrigir o código até o teste passar (verde).
3. Manter o teste na suíte como guarda permanente contra regressão.

Nunca corrija um bug sem antes ter um teste falhando que o evidencie — sem o vermelho inicial,
não há prova de que o teste pega o defeito nem de que a correção resolve a causa certa.

## Disciplina de "testar antes de entregar"
Antes de declarar uma mudança pronta ou pedir teste manual ao usuário, **valide você mesmo, E2E**:
build, suíte de testes, e quando aplicável `curl`/logs/execução real. Reporte o resultado
fielmente — se algo falhou, diga, com a saída.

## O que testar sempre
- Caminhos felizes **e** de erro.
- Bordas (vazio, nulo, limites numéricos, concorrência).
- Regressões: todo bug corrigido ganha um teste que falharia sem o fix.
