// Pure price formatter for the selected model. Costs are USD per 1M tokens.
// pi-extensions/statusline/price-format.ts keeps the same rules, with a 🏷 prefix.

export type PriceRates = { input?: unknown; output?: unknown }

const rate = (v: unknown): number | undefined =>
  typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : undefined

/** 2 decimals, up to 3 below 0.1 (0.016), more only when 3 would round a paid rate to 0. */
function decimal(value: number): string {
  if (value === 0) return "0.00"
  let digits = value >= 0.1 ? 2 : 3
  let s = value.toFixed(digits)
  while (Number(s) === 0 && digits < 6) s = value.toFixed(++digits)
  const [int, frac = ""] = s.split(".")
  let trimmed = frac
  while (trimmed.length > 2 && trimmed.endsWith("0")) trimmed = trimmed.slice(0, -1)
  return `${int}.${trimmed}`
}

/**
 * `$0.30/$1.20` (input/output; ASCII so it renders under GNU screen). Empty when a rate is unknown or both are 0
 * (free model), so the caller can omit the segment.
 */
export function formatModelPrice(rates: PriceRates | null | undefined): string {
  const input = rate(rates?.input)
  const output = rate(rates?.output)
  if (input === undefined || output === undefined || (input === 0 && output === 0)) return ""
  return `$${decimal(input)}/$${decimal(output)}`
}

function pick(entry: unknown): PriceRates | undefined {
  if (!entry || typeof entry !== "object") return undefined
  const { input, output } = entry as PriceRates
  return rate(input) !== undefined && rate(output) !== undefined ? { input, output } : undefined
}

/**
 * Base (untiered) rates of a model record's `cost`. The host lists tiers as an array
 * whose untiered entry has no `tier`; a models.dev-style object is used as is.
 */
export function baseRates(cost: unknown): PriceRates | undefined {
  if (Array.isArray(cost)) {
    const base = cost.find((t) => t && typeof t === "object" && (t as { tier?: unknown }).tier == null)
    return pick(base)
  }
  return pick(cost)
}
