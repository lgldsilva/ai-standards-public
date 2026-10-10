import test from "node:test"
import assert from "node:assert/strict"
import { formatUsage } from "./usage-format.ts"

const now = 1000000
test("windows with reset only on first, past windows dropped", () => {
  const r = formatUsage({ ok: true, windows: [
    { label: "5h", remaining_pct: 77, resets_at: now + 2 * 3600 + 13 * 60 },
    { label: "sem", remaining_pct: 59, resets_at: now + 5 * 86400 },
    { label: "old", remaining_pct: 1, resets_at: now - 5 },
  ] }, now)
  assert.deepEqual(r, ["⏳ 5h 77% ↻2h13 · sem 59%"])
})
test("balance formats and negative", () => {
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: 12.34, currency: "usd" } }, now), ["💰 $12.34"])
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: -2.5, currency: "USD" } }, now), ["💰 $-2.50"])
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: 3, currency: "EUR" } }, now), ["💰 3.00 EUR"])
})
test("stale marker and minutes", () => {
  const r = formatUsage({ ok: false, windows: [{ label: "5h", remaining_pct: 10, resets_at: now + 600 }], balance: null }, now)
  assert.deepEqual(r, ["⏳ 5h 10% ↻10m~"])
})
test("empty/invalid", () => {
  assert.deepEqual(formatUsage(null, now), [])
  assert.deepEqual(formatUsage({ ok: true, windows: [] }, now), [])
})
