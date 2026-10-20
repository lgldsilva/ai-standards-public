import test from "node:test"
import assert from "node:assert/strict"
import { catalogRates, formatUsd, messageCost } from "./catalog-price.ts"

const catalog = {
  openai: {
    models: {
      "gpt-6.1-sol": {
        cost: {
          input: 2, output: 10, cache_read: 0.1, cache_write: 2.5,
          tiers: [{ input: 4, output: 15, cache_read: 0.2, cache_write: 5, tier: { type: "context", size: 272000 } }],
        },
      },
      "free-model": { cost: { input: 0, output: 0 } },
      "no-cache": { cost: { input: 1, output: 3 } },
    },
  },
}

test("catalogRates: base, cache and context tiers from models.dev", () => {
  assert.deepEqual(catalogRates(catalog, "openai", "gpt-6.1-sol"), {
    input: 2, output: 10, cacheRead: 0.1, cacheWrite: 2.5,
    tiers: [{ size: 272000, rates: { input: 4, output: 15, cacheRead: 0.2, cacheWrite: 5 } }],
  })
  assert.deepEqual(catalogRates(catalog, "openai", "openai/gpt-6.1-sol")?.input, 2)
  assert.deepEqual(catalogRates(catalog, "openai", "no-cache"), { input: 1, output: 3, cacheRead: 1, cacheWrite: 1, tiers: [] })
})

test("catalogRates: free, unknown or malformed is undefined", () => {
  assert.equal(catalogRates(catalog, "openai", "free-model"), undefined)
  assert.equal(catalogRates(catalog, "openai", "nope"), undefined)
  assert.equal(catalogRates(catalog, "anthropic", "gpt-6.1-sol"), undefined)
  assert.equal(catalogRates(null, "openai", "gpt-6.1-sol"), undefined)
  assert.equal(catalogRates({ openai: { models: { x: { cost: { input: "2", output: 1 } } } } }, "openai", "x"), undefined)
})

test("messageCost: input, output+reasoning, cache read/write at their rates", () => {
  const rates = catalogRates(catalog, "openai", "gpt-6.1-sol")!
  // the stored OpenCode message shape: input excludes cache reads
  const tokens = { input: 2489, output: 12, reasoning: 0, cache: { read: 45568, write: 0 } }
  const expected = (2489 * 2 + 12 * 10 + 45568 * 0.1) / 1e6
  assert.ok(Math.abs(messageCost(tokens, rates) - expected) < 1e-12)
  assert.ok(Math.abs(messageCost({ output: 100, reasoning: 900 }, rates) - (1000 * 10) / 1e6) < 1e-12)
})

test("messageCost: prompts past a tier size use the tier rates", () => {
  const rates = catalogRates(catalog, "openai", "gpt-6.1-sol")!
  const big = { input: 10_000, output: 1000, cache: { read: 270_000, write: 0 } }
  assert.ok(Math.abs(messageCost(big, rates) - (10_000 * 4 + 1000 * 15 + 270_000 * 0.2) / 1e6) < 1e-12)
  const edge = { input: 2000, cache: { read: 270_000 } } // exactly 272k: base tier
  assert.ok(Math.abs(messageCost(edge, rates) - (2000 * 2 + 270_000 * 0.1) / 1e6) < 1e-12)
})

test("messageCost: missing or invalid tokens count as zero", () => {
  const rates = catalogRates(catalog, "openai", "no-cache")!
  assert.equal(messageCost(undefined, rates), 0)
  assert.equal(messageCost({ input: -5, output: Number.NaN }, rates), 0)
})

test("formatUsd", () => {
  assert.equal(formatUsd(0.4249), "$0.42")
  assert.equal(formatUsd(12.3), "$12.30")
  assert.equal(formatUsd(0.0042), "$0.004")
  assert.equal(formatUsd(0.0005), "$0.001")
  assert.equal(formatUsd(0), "")
  assert.equal(formatUsd(-1), "")
  assert.equal(formatUsd(Number.NaN), "")
})
