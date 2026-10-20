import test from "node:test"
import assert from "node:assert/strict"
import { formatUsage, formatReset, paceClass, usageParts, usedPct } from "./usage-format.ts"

const now = 1000000
test("reset on every window, past windows dropped", () => {
  const r = formatUsage({ ok: true, windows: [
    { label: "5h", remaining_pct: 77, resets_at: now + 2 * 3600 + 13 * 60 },
    { label: "sem", remaining_pct: 59, resets_at: now + 5 * 86400 + 4 * 3600 },
    { label: "old", remaining_pct: 1, resets_at: now - 5 },
  ] }, now)
  assert.deepEqual(r, ["⏳ 5h 23% ↻2h13 · sem 41% ↻5d4h"])
})
test("reset formats: 0h omitted, minutes, hours", () => {
  assert.equal(formatReset(now + 3 * 86400, now), " ↻3d")
  assert.equal(formatReset(now + 3 * 86400 + 4 * 3600, now), " ↻3d4h")
  assert.equal(formatReset(now + 2700, now), " ↻45m")
  assert.equal(formatReset(now + 7980, now), " ↻2h13")
})
test("usedPct: consumed share of a window, clamped to 0..100", () => {
  assert.equal(usedPct({ remaining_pct: 91 }), 9)
  assert.equal(usedPct({ remaining_pct: 0 }), 100)
  assert.equal(usedPct({ remaining_pct: 100 }), 0)
  assert.equal(usedPct({ remaining_pct: 120 }), 0)
})
test("pace classes", () => {
  const W = 18000
  const mk = (rem: number, left: number, ws: number | null = W) => ({ remaining_pct: rem, resets_at: now + left, window_s: ws })
  // half elapsed (left = W/2): used 40% -> ratio .8 green; 50% -> 1.0 amber; 70% -> 1.4 red
  assert.equal(paceClass(mk(60, W / 2), now), "g")
  assert.equal(paceClass(mk(50, W / 2), now), "a")
  assert.equal(paceClass(mk(30, W / 2), now), "r")
  assert.equal(paceClass(mk(0, W / 2), now), "r")
  assert.equal(paceClass(mk(60, W / 2), now, 0.7), "a")
  // early window (<5% elapsed)
  assert.equal(paceClass(mk(70, W - 100), now), "g")
  assert.equal(paceClass(mk(40, W - 100), now), "a")
  // unknown window_s: remaining-based fallback
  assert.equal(paceClass(mk(10, 100, null), now), "r")
  assert.equal(paceClass(mk(30, 100, null), now), "a")
  assert.equal(paceClass(mk(80, 100, null), now), "g")
})
test("red windows are coloured, not marked", () => {
  const r = formatUsage({ ok: true, windows: [
    { label: "sem", remaining_pct: 12, resets_at: now + 3 * 86400, window_s: 604800 },
    { label: "5h", remaining_pct: 90, resets_at: now + 3600, window_s: 18000 },
  ] }, now, 0.85)
  assert.deepEqual(r, ["⏳ sem 88% ↻3d · 5h 10% ↻1h00"])
})
test("balance formats and negative", () => {
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: 12.34, currency: "usd" } }, now), ["💰 $12.34"])
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: -2.5, currency: "USD" } }, now), ["💰 $-2.50"])
  assert.deepEqual(formatUsage({ ok: true, balance: { amount: 3, currency: "EUR" } }, now), ["💰 3.00 EUR"])
})
test("stale marker and minutes", () => {
  const r = formatUsage({ ok: false, windows: [{ label: "5h", remaining_pct: 10, resets_at: now + 600 }], balance: null }, now)
  assert.deepEqual(r, ["⏳ 5h 90% ↻10m~"])
})
test("without reset times", () => {
  const r = formatUsage({ ok: true, windows: [
    { label: "5h", remaining_pct: 77, resets_at: now + 7980 },
    { label: "sem", remaining_pct: 12, resets_at: now + 3 * 86400, window_s: 604800 },
  ] }, now, 0.85, false)
  assert.deepEqual(r, ["⏳ 5h 23% · sem 88%"])
})
test("parts carry pace tones; resets, separators and stale marker are muted", () => {
  const parts = usageParts({ ok: false, windows: [
    { label: "5h", remaining_pct: 0, resets_at: now + 600, window_s: 18000 },
    { label: "sem", remaining_pct: 90, resets_at: now + 2 * 86400, window_s: 604800 },
  ], balance: { amount: 1, currency: "USD" } }, now, 0.85)
  assert.deepEqual(parts, [
    [
      { text: "⏳ " },
      { text: "5h 100%", tone: "bad" },
      { text: " ↻10m", tone: "muted" },
      { text: " · ", tone: "muted" },
      { text: "sem 10%", tone: "good" },
      { text: " ↻2d", tone: "muted" },
    ],
    [{ text: "💰 $1.00", tone: "money" }, { text: "~", tone: "muted" }],
  ])
})
test("empty/invalid", () => {
  assert.deepEqual(formatUsage(null, now), [])
  assert.deepEqual(formatUsage({ ok: true, windows: [] }, now), [])
})
