// Pure price formatter for the selected model. Costs are USD per 1M tokens.
// statusline/opencode/price-format.ts keeps the same decimal rules, without the 🏷 prefix.

export type PriceRates = { input?: unknown; output?: unknown }

const rate = (v: unknown): number | undefined =>
	typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : undefined

/** 2 decimals, up to 3 below 0.1 (0.016), more only when 3 would round a paid rate to 0. */
function decimal(value: number): string {
	if (value === 0) return "0.00";
	let digits = value >= 0.1 ? 2 : 3;
	let s = value.toFixed(digits);
	while (Number(s) === 0 && digits < 6) s = value.toFixed(++digits);
	const [int, frac = ""] = s.split(".");
	let trimmed = frac;
	while (trimmed.length > 2 && trimmed.endsWith("0")) trimmed = trimmed.slice(0, -1);
	return `${int}.${trimmed}`;
}

/**
 * `🏷 $0.30/$1.20` (input/output) from ctx.model.cost. Empty when a rate is unknown
 * or both are 0 (free model), so the caller can clear the status.
 */
export function formatModelPrice(rates: PriceRates | null | undefined): string {
	const input = rate(rates?.input);
	const output = rate(rates?.output);
	if (input === undefined || output === undefined || (input === 0 && output === 0)) return "";
	return `🏷 $${decimal(input)}/$${decimal(output)}`;
}
