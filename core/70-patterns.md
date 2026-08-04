# 70 — Design and Cloud Patterns

> **Appendix (on-demand).** Not in the core always-essential set — consult when
> choosing patterns or observability vocabulary. Normative design limits stay in
> [40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md).

Patterns are vocabulary, not obligation. Apply what solves the real problem;
don't force a pattern where an `if` suffices (over-engineering is a smell — see
[40-engenharia.md](~/.config/ai-standards/core/40-engenharia.md)).

## Design patterns (GoF) — when to reach for each one

| Category | Pattern | Use when… |
|---|---|---|
| **Creational** | Factory / Abstract Factory | creation varies by context and should not leak to the client |
| | Builder | object with many optional parameters (avoids telescoping constructor) |
| | Singleton | **caution** — it's almost always misapplied DI; prefer injecting a single instance |
| **Structural** | Adapter | fit an incompatible interface (ports & adapters / hexagonal) |
| | Decorator | add behavior without inheritance (e.g., middleware, I/O wrappers) |
| | Facade | provide a simple facade to a complex subsystem |
| **Behavioral** | Strategy | swap algorithm at runtime (kills the giant `switch` — cf. Open/Closed) |
| | Observer | react to events without coupling emitter to consumer (pub/sub) |
| | Command | encapsulate action as object (queue, undo, retry) |

**Why:** the value of a pattern is communicating intent. "This is a Strategy" says more
to the reader than 40 lines of `if/else`.

## Cloud patterns (Azure Well-Architected + resilience)

The 5 pillars of the **Well-Architected Framework** guide architecture trade-offs:

| Pillar | Question it forces |
|---|---|
| Reliability | Does the system recover from partial failures on its own? |
| Security | Defense in depth; least privilege; secrets outside code |
| Cost Optimization | Am I paying for idle capacity? |
| Operational Excellence | Can I deploy, observe, and roll back with confidence? |
| Performance Efficiency | Does it scale horizontally under load? |

Recurring resilience patterns (applicable to any cloud/stack):

| Pattern | Addresses |
|---|---|
| **Retry with backoff + jitter** | transient network/upstream failures (never infinite retry nor blind synchronous retry) |
| **Circuit Breaker** | stop hammering a dependency that is already down; fail fast |
| **Timeout via context** | every network/DB call has a deadline (see [ref/deepwork-ops.md](~/.config/ai-standards/ref/deepwork-ops.md)) |
| **Bulkhead** | isolate resources so a failure doesn't sink the whole system |
| **Idempotency** | reprocess message/request without duplicate side effects |

## 12-Factor App (essence)

Config in the **environment** (not in code); dependencies **declared and isolated**;
processes **stateless**; logs as **stream** to stdout; **dev/prod parity**;
build → release → run **separated**. The goal is portability and predictable deployment.

## Observability — the 3 pillars

| Pillar | Purpose | Rule |
|---|---|---|
| **Logs** | what happened (discrete event) | structured (JSON), with level; never bare `System.out` |
| **Metrics** | aggregate trend (latency, error, throughput) | RED/USE; alert on symptom, not cause |
| **Traces** | the path of a request across services | propagate **correlation/trace id** end to end |

**Why:** without a correlation id, a production error that crosses 3 services is
impossible to trace — each service logs correctly in isolation, the journey disappears
(same kind of integration bug described in [90-deepwork.md](~/.config/ai-standards/core/90-deepwork.md#rule-4--cross-cutting-review-before-merge)).
