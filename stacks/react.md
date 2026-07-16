# Stack: React / Next.js

Applies the core ([../core/](~/.config/ai-standards/core)) with the JS/TS ecosystem.

## Tools
| Standard | Tool |
|---|---|
| Unit/component test | **Vitest** + Testing Library |
| E2E | **Playwright** |
| Coverage | Vitest coverage (v8/istanbul) |
| Mutation | **Stryker Mutator** |
| Property-based | **fast-check** |
| Lint/format | ESLint + Prettier + `tsc --noEmit` + Sonar |
| Dep security | `npm audit` / OWASP dependency-check |

## Commands
```bash
npm run test                 # Vitest (unit/component)
npm run test -- --coverage   # coverage
npx playwright test          # E2E
npx stryker run              # mutation
npm run lint && npx tsc --noEmit   # lint + type-check
npm audit --audit-level=high # dependency vulnerabilities
```

## Coverage gate ≥ 90% (vitest.config.ts)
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
test('formatCurrency is inverse of parseCurrency', () => {
  fc.assert(fc.property(fc.integer({ min: 0, max: 1e9 }), (centavos) => {
    expect(parseCurrency(formatCurrency(centavos))).toBe(centavos)
  }))
})
```

## Design
- Small, pure components; logic in hooks/testable services outside JSX.
- No god components: extract hooks and subcomponents. Props ≤ 4 → use config object.
- Server state (React Query/SWR) separated from UI state.
