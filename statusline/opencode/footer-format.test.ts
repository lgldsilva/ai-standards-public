import test from "node:test"
import assert from "node:assert/strict"
import { cavemanLabel, fitFooter, footerSegments, placeFooter } from "./footer-format.ts"

const all = footerSegments({
  cache: "cache 4m02",
  usage: ["5h 23% (2h13), sem 41% (5d4h)", "$12.34 left"],
  usageCompact: ["5h 23%, sem 41%", "$12.34 left"],
  price: "$0.30/$1.20",
  caveman: "caveman",
})
const FULL = "cache 4m02 · 5h 23% (2h13), sem 41% (5d4h) · $12.34 left · $0.30/$1.20/M · caveman"

test("segments in priority order, empty ones skipped", () => {
  assert.deepEqual(all.map((s) => s.text), ["cache 4m02", "5h 23% (2h13), sem 41% (5d4h)", "$12.34 left", "$0.30/$1.20/M", "caveman"])
  assert.deepEqual(footerSegments({ price: "$1.00/$2.00" }), [{ text: "$1.00/$2.00/M" }])
  assert.deepEqual(footerSegments({ cache: "", usage: [], price: "", caveman: "" }), [])
  assert.deepEqual(footerSegments({}), [])
})

test("full line when it fits or the width is unknown", () => {
  assert.equal(fitFooter(all, 200), FULL)
  assert.equal(fitFooter(all, FULL.length), FULL)
  assert.equal(fitFooter(all, -1), FULL)
  assert.equal(fitFooter(all, Number.NaN), FULL)
})

test("compact fallbacks before dropping segments", () => {
  assert.equal(fitFooter(all, FULL.length - 1), "cache 4m02 · 5h 23%, sem 41% · $12.34 left · $0.30/$1.20/M · caveman")
})

test("drops lowest-priority segments, never cuts one in half", () => {
  assert.equal(fitFooter(all, 50), "cache 4m02 · 5h 23%, sem 41% · $12.34 left")
  assert.equal(fitFooter(all, 30), "cache 4m02 · 5h 23%, sem 41%")
  assert.equal(fitFooter(all, 12), "cache 4m02")
  assert.equal(fitFooter(all, 9), "")
  assert.equal(fitFooter(all, 0), "")
  assert.equal(fitFooter([], 0), "")
})

test("caveman label", () => {
  assert.equal(cavemanLabel("full\n"), "caveman")
  assert.equal(cavemanLabel(" LITE "), "caveman:lite")
  assert.equal(cavemanLabel("wenyan-ultra!"), "caveman:wenyan-ultra")
  assert.equal(cavemanLabel("off"), "")
  assert.equal(cavemanLabel(""), "")
  assert.equal(cavemanLabel(null), "")
})

test("footer is plain ASCII apart from the separator", () => {
  assert.match(FULL.replaceAll(" · ", " "), /^[\x20-\x7e]+$/)
})

test("placeFooter: inline when the full line fits after directory:branch", () => {
  const p = placeFooter(all, { width: 200, location: 20, trailing: 33, gap: 2 })
  assert.deepEqual(p, { line: FULL, width: FULL.length })
})

test("placeFooter: compact inline before giving up the line", () => {
  const compact = "cache 4m02 · 5h 23%, sem 41% · $12.34 left · $0.30/$1.20/M · caveman"
  const p = placeFooter(all, { width: 20 + 2 + compact.length + 2 + 33, location: 20, trailing: 33, gap: 2 })
  assert.deepEqual(p, { line: compact, width: compact.length })
})

test("placeFooter: own full-width line when path+branch leave no room", () => {
  const p = placeFooter(all, { width: 120, location: 60, trailing: 33, gap: 2 })
  assert.deepEqual(p, { line: FULL, width: 120 })
  const narrow = placeFooter(all, { width: 50, location: 40, trailing: 33, gap: 2 })
  assert.equal(narrow.width, 50)
  assert.equal(narrow.line, fitFooter(all, 50))
})

test("placeFooter: unmeasured row or nothing to show", () => {
  assert.deepEqual(placeFooter(all, { width: 0, location: 10, trailing: 33, gap: 2 }), { line: "", width: 0 })
  assert.deepEqual(placeFooter([], { width: 100, location: 10, trailing: 33, gap: 2 }), { line: "", width: 0 })
})
