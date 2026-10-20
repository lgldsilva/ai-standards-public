// Pure formatter for ai-usage cache schema v1. Same output as statusline/usage/lib/render.sh in
// colour mode: `⏳ 5h 23% ↻2h13 · sem 41% ↻3d4h`, `💰 $12.34`, each window coloured by pace.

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
  if (s < 3600) return ` ↻${Math.floor(s / 60)}m`
  if (s < 86400) return ` ↻${Math.floor(s / 3600)}h${pad2(Math.floor((s % 3600) / 60))}`
  const h = Math.floor((s % 86400) / 3600)
  return ` ↻${Math.floor(s / 86400)}d${h > 0 ? `${h}h` : ""}`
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

/** Colour role of a footer part; the plugin maps it to theme colours. */
export type Tone = "muted" | "good" | "warn" | "bad" | "money" | "caveman"
export type Part = { text: string; tone?: Tone }

const PACE_TONE = { g: "good", a: "warn", r: "bad" } as const

export const partsText = (parts: Part[]): string => parts.map((p) => p.text).join("")

/**
 * Usage as styled segments: `⏳ 5h 23% ↻2h13 · sem 41% ↻3d4h` (window coloured by pace, reset
 * times muted) and `💰 $12.34`. A muted "~" ends the last segment when the cache is stale.
 * `withResets: false` drops the reset times for narrow footers.
 */
export function usageParts(
  cache: UsageCache | null | undefined,
  now: number,
  paceOk = envPaceOk(),
  withResets = true,
): Part[][] {
  if (!cache || typeof cache !== "object") return []
  const windows = (Array.isArray(cache.windows) ? cache.windows : []).filter(
    (w) => w.resets_at == null || w.resets_at > now,
  )
  const out: Part[][] = []
  if (windows.length) {
    const parts: Part[] = [{ text: "⏳ " }]
    windows.forEach((w, i) => {
      if (i > 0) parts.push({ text: " · ", tone: "muted" })
      parts.push({ text: `${w.label ?? ""} ${usedPct(w)}%`, tone: PACE_TONE[paceClass(w, now, paceOk)] })
      const reset = withResets ? formatReset(w.resets_at, now) : ""
      if (reset) parts.push({ text: reset, tone: "muted" })
    })
    out.push(parts)
  }
  const btxt = formatBalance(cache.balance)
  if (btxt) out.push([{ text: `💰 ${btxt}`, tone: "money" }])
  if (out.length && cache.ok === false) out[out.length - 1].push({ text: "~", tone: "muted" })
  return out
}

/** Plain text of usageParts(), one string per segment. */
export function formatUsage(
  cache: UsageCache | null | undefined,
  now: number,
  paceOk = envPaceOk(),
  withResets = true,
): string[] {
  return usageParts(cache, now, paceOk, withResets).map(partsText)
}
