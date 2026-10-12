// Pure formatter for ai-usage cache schema v1. Same rules as statusline/usage/lib/render.sh (plain mode),
// but ASCII-only: GNU screen and many terminal fonts cannot render the emoji/arrow glyphs.

export type UsageWindow = {
  label?: string
  remaining_pct?: number | null
  resets_at?: number | null
  window_s?: number | null
}
export type UsageCache = {
  ok?: boolean
  windows?: UsageWindow[] | null
  balance?: { amount?: number | null; currency?: string | null } | null
}

/** AI_USAGE_PACE_OK (default 0.85); invalid values fall back to the default. */
function envPaceOk(): number {
  const v = Number(typeof process !== "undefined" ? process.env?.AI_USAGE_PACE_OK : undefined)
  return Number.isFinite(v) && v > 0 ? v : 0.85
}

const pad2 = (n: number) => String(n).padStart(2, "0")

export function formatMoney(value: number): string {
  const sign = value < 0 ? "-" : ""
  const cents = Math.round(Math.abs(value) * 100)
  return `${sign}${Math.floor(cents / 100)}.${pad2(cents % 100)}`
}

export function formatReset(resetsAt: number | null | undefined, now: number): string {
  if (resetsAt == null || resetsAt <= now) return ""
  const s = resetsAt - now
  if (s < 3600) return ` (${Math.floor(s / 60)}m)`
  if (s < 86400) return ` (${Math.floor(s / 3600)}h${pad2(Math.floor((s % 3600) / 60))})`
  const h = Math.floor((s % 86400) / 3600)
  return ` (${Math.floor(s / 86400)}d${h > 0 ? `${h}h` : ""})`
}

/** Consumed share shown for a window (the cache stores what remains). */
export function usedPct(w: UsageWindow): number {
  const rem = Math.floor(Number(w.remaining_pct ?? 0) || 0)
  return Math.min(100, Math.max(0, 100 - rem))
}

/** Pace class of a window: "g" within budget, "a" on pace, "r" will run out before renewal. */
export function paceClass(w: UsageWindow, now: number, paceOk = 0.85): "g" | "a" | "r" {
  const rem = Math.floor(Number(w.remaining_pct ?? 0) || 0)
  const ws = Number(w.window_s ?? 0) || 0
  const ra = typeof w.resets_at === "number" ? w.resets_at : null
  if (rem <= 0) return "r"
  if (ws <= 0 || ra == null) return rem < 20 ? "r" : rem < 50 ? "a" : "g"
  const used = (100 - rem) / 100
  const elapsed = Math.min(1, Math.max(0, 1 - (ra - now) / ws))
  if (elapsed < 0.05) return used > 0.5 ? "a" : "g"
  const ratio = used / elapsed
  return ratio <= paceOk ? "g" : ratio <= 1 ? "a" : "r"
}

function formatBalance(b: UsageCache["balance"]): string {
  if (!b || typeof b !== "object" || typeof b.amount !== "number" || !Number.isFinite(b.amount)) return ""
  const cur = (b.currency ?? "").toUpperCase()
  const m = formatMoney(b.amount)
  if (cur === "USD") return `$${m}`
  if (cur === "CNY") return `¥${m}`
  return cur === "" ? m : `${m} ${cur}`
}

/**
 * Returns segments like ["5h 23% (2h13), sem 41% (3d4h)", "$12.34 left"]: consumed share and time to reset
 * per window, red windows get "!" after the percentage, "~" is appended to the last segment when stale.
 * `withResets: false` drops the reset times for narrow footers.
 */
export function formatUsage(
  cache: UsageCache | null | undefined,
  now: number,
  paceOk = envPaceOk(),
  withResets = true,
): string[] {
  if (!cache || typeof cache !== "object") return []
  const windows = (Array.isArray(cache.windows) ? cache.windows : []).filter(
    (w) => w.resets_at == null || w.resets_at > now,
  )
  const wtxt = windows
    .map(
      (w) =>
        `${w.label ?? ""} ${usedPct(w)}%${paceClass(w, now, paceOk) === "r" ? "!" : ""}${withResets ? formatReset(w.resets_at, now) : ""}`,
    )
    .join(", ")
  const btxt = formatBalance(cache.balance)
  const out: string[] = []
  if (wtxt) out.push(wtxt)
  if (btxt) out.push(`${btxt} left`)
  if (out.length && cache.ok === false) out[out.length - 1] += "~"
  return out
}
