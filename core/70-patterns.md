# 70 — Padrões de Design e de Nuvem

Padrões são vocabulário, não obrigação. Aplique o que resolve o problema real;
não force um padrão onde um `if` resolve (over-engineering é um smell — ver
[40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md)).

## Padrões de design (GoF) — quando alcançar cada um

| Categoria | Padrão | Use quando… |
|---|---|---|
| **Criacional** | Factory / Abstract Factory | a criação varia por contexto e não deve vazar para o cliente |
| | Builder | objeto com muitos parâmetros opcionais (evita telescoping constructor) |
| | Singleton | **cuidado** — quase sempre é DI mal-feita; prefira injetar instância única |
| **Estrutural** | Adapter | encaixar uma interface incompatível (ports & adapters / hexagonal) |
| | Decorator | adicionar comportamento sem herança (ex.: middleware, wrappers de I/O) |
| | Facade | dar uma fachada simples a um subsistema complexo |
| **Comportamental** | Strategy | trocar algoritmo em runtime (mata o `switch` gigante — cf. Open/Closed) |
| | Observer | reagir a eventos sem acoplar emissor a consumidor (pub/sub) |
| | Command | encapsular ação como objeto (fila, undo, retry) |

**Por quê:** o valor do padrão é comunicar intenção. "Isto é uma Strategy" diz mais
a quem lê do que 40 linhas de `if/else`.

## Padrões de nuvem (Azure Well-Architected + resiliência)

Os 5 pilares do **Well-Architected Framework** guiam trade-offs de arquitetura:

| Pilar | Pergunta que ele força |
|---|---|
| Confiabilidade | O sistema se recupera de falhas parciais sozinho? |
| Segurança | Defesa em profundidade; least privilege; segredos fora do código |
| Otimização de custo | Estou pagando por capacidade ociosa? |
| Excelência operacional | Consigo deployar, observar e reverter com confiança? |
| Eficiência de desempenho | Escala horizontalmente sob carga? |

Padrões de resiliência recorrentes (aplicáveis a qualquer nuvem/stack):

| Padrão | Resolve |
|---|---|
| **Retry com backoff + jitter** | falhas transitórias de rede/upstream (nunca retry infinito nem síncrono cego) |
| **Circuit Breaker** | parar de martelar um dependente que já está caído; falhar rápido |
| **Timeout via context** | toda chamada de rede/DB tem prazo (ver [90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md)) |
| **Bulkhead** | isolar recursos para que uma falha não afunde o sistema todo |
| **Idempotência** | reprocessar mensagem/requisição sem efeito colateral duplicado |

## 12-Factor App (essência)

Config no **ambiente** (não no código); dependências **declaradas e isoladas**;
processos **stateless**; logs como **stream** para stdout; **dev/prod paridade**;
build → release → run **separados**. O objetivo é portabilidade e deploy previsível.

## Observabilidade — os 3 pilares

| Pilar | Serve para | Regra |
|---|---|---|
| **Logs** | o que aconteceu (evento discreto) | estruturados (JSON), com nível; nunca `System.out` solto |
| **Métricas** | tendência agregada (latência, erro, throughput) | RED/USE; alertar sobre sintoma, não causa |
| **Traces** | o caminho de uma requisição entre serviços | propague **correlation/trace id** ponta a ponta |

**Por quê:** sem correlation id, um erro em produção que cruza 3 serviços é
impossível de rastrear — cada serviço loga certo isolado, a jornada some
(mesmo tipo de bug de integração descrito em [90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md#regra-4--cross-cutting-review-antes-do-merge)).
