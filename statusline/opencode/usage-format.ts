// Pure formatter for ai-usage cache schema v1. Mirrors statusline/usage/lib/render.sh (plain mode).

export type UsageWindow = { label?: string; remaining_pct?: number | null; resets_at?: number | null }
export type UsageCache = {
  ok?: boolean
  windows?: UsageWindow[] | null
  balance?: { amount?: number | null; currency?: string | null } | null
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
  return ` ↻${Math.floor(s / 86400)}d`
}

function formatBalance(b: UsageCache["balance"]): string {
  if (!b || typeof b !== "object" || typeof b.amount !== "number" || !Number.isFinite(b.amount)) return ""
  const cur = (b.currency ?? "").toUpperCase()
  const m = formatMoney(b.amount)
  if (cur === "USD") return `$${m}`
  if (cur === "CNY") return `¥${m}`
  return cur === "" ? m : `${m} ${cur}`
}

/** Returns segments like ["⏳ 5h 77% ↻2h13 · sem 59%", "💰 $12.34"] ("~" appended to the last when stale). */
export function formatUsage(cache: UsageCache | null | undefined, now: number): string[] {
  if (!cache || typeof cache !== "object") return []
  const windows = (Array.isArray(cache.windows) ? cache.windows : []).filter(
    (w) => w.resets_at == null || w.resets_at > now,
  )
  const wtxt = windows
    .map((w, i) => `${w.label ?? ""} ${w.remaining_pct ?? 0}%${i === 0 ? formatReset(w.resets_at, now) : ""}`)
    .join(" · ")
  const btxt = formatBalance(cache.balance)
  const out: string[] = []
  if (wtxt) out.push(`⏳ ${wtxt}`)
  if (btxt) out.push(`💰 ${btxt}`)
  if (out.length && cache.ok === false) out[out.length - 1] += "~"
  return out
}
