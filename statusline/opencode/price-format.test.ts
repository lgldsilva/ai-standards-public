import test from "node:test"
import assert from "node:assert/strict"
import { baseRates, formatModelPrice } from "./price-format.ts"

test("two decimals, trailing zeros trimmed only past the second", () => {
  assert.equal(formatModelPrice({ input: 0.3, output: 1.2 }), "🏷 $0.30/$1.20")
  assert.equal(formatModelPrice({ input: 1.25, output: 4.25 }), "🏷 $1.25/$4.25")
  assert.equal(formatModelPrice({ input: 0.15, output: 0.6 }), "🏷 $0.15/$0.60")
  assert.equal(formatModelPrice({ input: 12.5, output: 100 }), "🏷 $12.50/$100.00")
})

test("up to three decimals below 0.1, then more only for tiny paid rates", () => {
  assert.equal(formatModelPrice({ input: 0.06, output: 0.016 }), "🏷 $0.06/$0.016")
  assert.equal(formatModelPrice({ input: 0.012, output: 0.1 }), "🏷 $0.012/$0.10")
  assert.equal(formatModelPrice({ input: 0.0002, output: 0.0004 }), "🏷 $0.0002/$0.0004")
})

test("one zero rate is shown, both zero (free) or unknown is empty", () => {
  assert.equal(formatModelPrice({ input: 0, output: 1.2 }), "🏷 $0.00/$1.20")
  assert.equal(formatModelPrice({ input: 0, output: 0 }), "")
  assert.equal(formatModelPrice(undefined), "")
  assert.equal(formatModelPrice(null), "")
  assert.equal(formatModelPrice({}), "")
  assert.equal(formatModelPrice({ input: Number.NaN, output: 1 }), "")
  assert.equal(formatModelPrice({ input: -1, output: 2 }), "")
  assert.equal(formatModelPrice({ input: "0.3", output: 1.2 }), "")
})

test("baseRates picks the untiered entry of a v2 cost list", () => {
  const cost = [
    { tier: { type: "context", size: 512000 }, input: 0.6, output: 2.4, cache: { read: 0.12, write: 0 } },
    { input: 0.3, output: 1.2, cache: { read: 0.06, write: 0 } },
  ]
  assert.deepEqual(baseRates(cost), { input: 0.3, output: 1.2 })
  assert.equal(formatModelPrice(baseRates(cost)), "🏷 $0.30/$1.20")
})

test("baseRates: tiers only, empty, missing, or models.dev-style object", () => {
  assert.equal(baseRates([{ tier: { type: "context", size: 1 }, input: 1, output: 2 }]), undefined)
  assert.equal(baseRates([]), undefined)
  assert.equal(baseRates(undefined), undefined)
  assert.equal(baseRates([{ input: "x", output: 2 }]), undefined)
  assert.deepEqual(baseRates({ input: 0.3, output: 1.2, cache_read: 0.06 }), { input: 0.3, output: 1.2 })
})
