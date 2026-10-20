// API-equivalent pricing for subscription providers. OpenCode lists OAuth/subscription models
// (e.g. `openai` through ChatGPT/Codex login) with an empty cost, so neither the price nor the
// session cost shows. The public models.dev catalog that OpenCode caches still has the list
// price; these pure helpers turn it into rates and estimate what a session would cost on the API.

/** USD per 1M tokens. `tiers` apply once the prompt (input + cache) exceeds `size` tokens. */
export type Rates = {
  input: number
  output: number
  cacheRead: number
  cacheWrite: number
  tiers: { size: number; rates: Omit<Rates, "tiers"> }[]
}

export type MessageTokens = {
  input?: number
  output?: number
  reasoning?: number
  cache?: { read?: number; write?: number }
}

const num = (v: unknown): number | undefined => (typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : undefined)

function flat(cost: any): Omit<Rates, "tiers"> | undefined {
  const input = num(cost?.input)
  const output = num(cost?.output)
  if (input === undefined || output === undefined) return undefined
  return { input, output, cacheRead: num(cost?.cache_read) ?? input, cacheWrite: num(cost?.cache_write) ?? input }
}

/** Rates of `providerID`/`modelID` in a models.dev catalog object; undefined when absent or free. */
export function catalogRates(catalog: any, providerID: string, modelID: string): Rates | undefined {
  const models = catalog?.[providerID]?.models
  const cost = models?.[modelID]?.cost ?? models?.[modelID.split("/").pop() ?? ""]?.cost
  const base = flat(cost)
  if (!base || (base.input === 0 && base.output === 0)) return undefined
  const tiers = (Array.isArray(cost?.tiers) ? cost.tiers : [])
    .map((t: any) => ({ size: num(t?.tier?.size), rates: flat(t) }))
    .filter((t: any): t is Rates["tiers"][number] => t.size !== undefined && t.rates !== undefined)
    .sort((a: { size: number }, b: { size: number }) => a.size - b.size)
  return { ...base, tiers }
}

/** USD for one assistant message; reasoning is billed as output, as OpenCode does. */
export function messageCost(tokens: MessageTokens | undefined, rates: Rates): number {
  if (!tokens) return 0
  const input = num(tokens.input) ?? 0
  const output = (num(tokens.output) ?? 0) + (num(tokens.reasoning) ?? 0)
  const read = num(tokens.cache?.read) ?? 0
  const write = num(tokens.cache?.write) ?? 0
  const prompt = input + read + write
  const r = rates.tiers.filter((t) => prompt > t.size).at(-1)?.rates ?? rates
  return (input * r.input + output * r.output + read * r.cacheRead + write * r.cacheWrite) / 1_000_000
}

/** `$0.42`, `$12.30`, `$0.004` below a cent; "" for zero or invalid. */
export function formatUsd(value: number): string {
  if (!Number.isFinite(value) || value <= 0) return ""
  if (value < 0.01) return `$${value.toFixed(3).replace(/0+$/, "")}`
  return `$${value.toFixed(2)}`
}
