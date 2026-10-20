import test from "node:test"
import assert from "node:assert/strict"
import { cavemanLabel, displayWidth, fitFooter, footerSegments, lineWidth, placeFooter } from "./footer-format.ts"
import { partsText, usageParts } from "./usage-format.ts"

const now = 1_000_000
const cache = {
  ok: true,
  windows: [
    { label: "5h", remaining_pct: 77, resets_at: now + 7980 },
    { label: "sem", remaining_pct: 59, resets_at: now + 5 * 86400 + 4 * 3600 },
  ],
  balance: { amount: 12.34, currency: "USD" },
}
const all = footerSegments({
  cache: "cache 4m02",
  usage: usageParts(cache, now),
  usageCompact: usageParts(cache, now, 0.85, false),
  price: "$0.30/$1.20",
  caveman: cavemanLabel("full"),
})
const text = (parts: { text: string }[]) => partsText(parts)
const FULL = "cache 4m02  ⏳ 5h 23% ↻2h13 · sem 41% ↻5d4h  💰 $12.34  🏷 $0.30/$1.20  🗿 [CAVEMAN]"
const COMPACT = "cache 4m02  ⏳ 5h 23% · sem 41%  💰 $12.34  🏷 $0.30/$1.20  🗿 [CAVEMAN]"

test("displayWidth counts emoji as two columns", () => {
  assert.equal(displayWidth("abc"), 3)
  assert.equal(displayWidth("⏳ 5h"), 5)
  assert.equal(displayWidth("💰🏷🗿"), 6)
  assert.equal(displayWidth("↻ · …"), 5)
})

test("segments in priority order with tones, empty ones skipped", () => {
  assert.equal(text(fitFooter(all, -1)), FULL)
  assert.deepEqual(all[0].parts, [{ text: "cache 4m02", tone: "muted" }])
  assert.deepEqual(all.at(-1)?.parts, [{ text: "🗿 [CAVEMAN]", tone: "caveman" }])
  assert.deepEqual(footerSegments({ price: "$1.00/$2.00" }), [{ parts: [{ text: "🏷 $1.00/$2.00" }] }])
  assert.deepEqual(footerSegments({ cache: "", usage: [], price: "", caveman: "" }), [])
})

test("fitFooter: full, then compact, then drops whole segments", () => {
  const full = lineWidth(fitFooter(all, -1))
  assert.equal(text(fitFooter(all, full)), FULL)
  assert.equal(text(fitFooter(all, full - 1)), COMPACT)
  assert.equal(text(fitFooter(all, 40)), "cache 4m02  ⏳ 5h 23% · sem 41%")
  assert.equal(text(fitFooter(all, 10)), "cache 4m02")
  assert.deepEqual(fitFooter(all, 9), [])
  assert.deepEqual(fitFooter([], 0), [])
})

test("caveman badge matches the shell renderer", () => {
  assert.equal(cavemanLabel("full\n"), "🗿 [CAVEMAN]")
  assert.equal(cavemanLabel(" lite "), "🗿 [CAVEMAN:LITE]")
  assert.equal(cavemanLabel("wenyan-ultra!"), "🗿 [CAVEMAN:WENYAN-ULTRA]")
  assert.equal(cavemanLabel("off"), "")
  assert.equal(cavemanLabel(null), "")
})

test("no glyphs that common fonts lack", () => {
  assert.doesNotMatch(FULL, /🪨|⎇|[\u{F0000}-\u{FFFFF}\u{E000}-\u{F8FF}]/u)
})

test("placeFooter: inline full, inline compact, else own full-width line", () => {
  const full = lineWidth(fitFooter(all, -1))
  const compact = displayWidth(COMPACT)
  assert.deepEqual(placeFooter(all, { width: 20 + 2 + full + 2 + 33, location: 20, trailing: 33, gap: 2 }).width, full)
  const c = placeFooter(all, { width: 20 + 2 + compact + 2 + 33, location: 20, trailing: 33, gap: 2 })
  assert.equal(text(c.parts), COMPACT)
  assert.equal(c.width, compact)
  const own = placeFooter(all, { width: 120, location: 60, trailing: 33, gap: 2 })
  assert.equal(own.width, 120)
  assert.equal(text(own.parts), FULL)
})

test("subscription models: estimated price and API-equivalent cost are marked ≈", () => {
  const segs = footerSegments({ price: "$2.00/$10.00", priceEstimated: true, cost: "$0.42" })
  assert.deepEqual(segs, [
    { parts: [{ text: "💵 ≈$0.42", tone: "money" }] },
    { parts: [{ text: "🏷 ≈$2.00/$10.00" }] },
  ])
  assert.deepEqual(footerSegments({ price: "$2.00/$10.00" }), [{ parts: [{ text: "🏷 $2.00/$10.00" }] }])
})

test("placeFooter: unmeasured row or nothing to show", () => {
  assert.deepEqual(placeFooter(all, { width: 0, location: 10, trailing: 33, gap: 2 }), { parts: [], width: 0 })
  assert.deepEqual(placeFooter([], { width: 100, location: 10, trailing: 33, gap: 2 }), { parts: [], width: 0 })
})
