# Stack: React / Next.js

Aplica o núcleo ([../core/](~/.config/ai-standards/core)) com o ecossistema JS/TS.

## Ferramentas
| Padrão | Ferramenta |
|---|---|
| Teste unitário/componente | **Vitest** + Testing Library |
| E2E | **Playwright** |
| Cobertura | Vitest coverage (v8/istanbul) |
| Mutação | **Stryker Mutator** |
| Property-based | **fast-check** |
| Lint/format | ESLint + Prettier + `tsc --noEmit` + Sonar |
| Segurança deps | `npm audit` / OWASP dependency-check |

## Comandos
```bash
npm run test                 # Vitest (unit/componente)
npm run test -- --coverage   # cobertura
npx playwright test          # E2E
npx stryker run              # mutação
npm run lint && npx tsc --noEmit   # lint + type-check
npm audit --audit-level=high # vulnerabilidades de deps
```

## Gate de cobertura ≥ 90% (vitest.config.ts)
```ts
import { defineConfig } from 'vitest/config'
export default defineConfig({
  test: {
    coverage: {
      provider: 'v8',
      thresholds: { lines: 90, branches: 90, functions: 90, statements: 90 },
    },
  },
})
```

## Property-based (fast-check)
```ts
import fc from 'fast-check'
test('formatarMoeda é inverso de parsearMoeda', () => {
  fc.assert(fc.property(fc.integer({ min: 0, max: 1e9 }), (centavos) => {
    expect(parsearMoeda(formatarMoeda(centavos))).toBe(centavos)
  }))
})
```

## Design
- Componentes pequenos e puros; lógica em hooks/serviços testáveis fora do JSX.
- Sem god components: extraia hooks e subcomponentes. Props ≤ 4 → use objeto de config.
- Estado de servidor (React Query/SWR) separado de estado de UI.
