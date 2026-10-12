/** Shared prompt-cache countdown and idle-compaction policy for pi and OpenCode. */

export type CacheKind = "exact" | "floor";

export interface CacheDeadline {
	kind: CacheKind;
	/** Epoch milliseconds when the guaranteed window ends. */
	expiresAt: number;
}

export interface IdleCompactConfig {
	enabled: boolean;
	idleAfterMs: number;
	marginMs: number;
	minTokens: number;
}

export interface IdleCompactInput {
	enabled: boolean;
	now: number;
	/** Epoch ms of the last user or turn activity. Null when unknown. */
	idleSince: number | null;
	idleAfterMs: number;
	deadline: CacheDeadline | null;
	marginMs: number;
	contextTokens: number | null;
	minTokens: number;
	inFlight: boolean;
	composerDirty: boolean;
	alreadyFiredForWindow: boolean;
}

const TTL_RE = /^(\d+)([smhd])$/;

export function parseTtlMs(value: string | undefined): number | null {
	if (!value) return null;
	const match = TTL_RE.exec(value.trim());
	if (!match) return null;
	const amount = Number(match[1]);
	if (!Number.isFinite(amount) || amount <= 0) return null;
	const unit = match[2];
	const scale = unit === "s" ? 1000 : unit === "m" ? 60_000 : unit === "h" ? 3_600_000 : 86_400_000;
	return amount * scale;
}

function envPositive(env: Record<string, string | undefined>, name: string, fallback: number): number {
	const raw = env[name];
	if (raw == null || raw === "") return fallback;
	const value = Number(raw);
	if (!Number.isFinite(value) || value < 0) return fallback;
	return value;
}

function idleCompactEnabled(env: Record<string, string | undefined>): boolean {
	const raw = env.AI_STATUSLINE_IDLE_COMPACT?.trim().toLowerCase();
	if (raw == null || raw === "") return true;
	return !["0", "false", "off", "no"].includes(raw);
}

export function idleCompactConfig(env: Record<string, string | undefined>): IdleCompactConfig {
	return {
		enabled: idleCompactEnabled(env),
		idleAfterMs: envPositive(env, "AI_STATUSLINE_IDLE_COMPACT_AFTER", 180) * 1000,
		marginMs: envPositive(env, "AI_STATUSLINE_CACHE_COMPACT_MARGIN", 45) * 1000,
		minTokens: envPositive(env, "AI_STATUSLINE_IDLE_COMPACT_MIN_TOKENS", 8000),
	};
}

/** OpenAI GPT-5.6+ and GPT-6 have a 30 minute guaranteed floor. Older models do not. */
export function openAIFloorModel(modelID: string): boolean {
	return /gpt-(5\.6|6)(\b|[.-])/i.test(modelID);
}

export function providerFamily(provider: string): "anthropic" | "openai" | "other" {
	const id = provider.toLowerCase();
	if (id.includes("anthropic") || id.includes("claude")) return "anthropic";
	if (id.includes("openai") || id.includes("codex")) return "openai";
	return "other";
}

/**
 * Countdown for a provider whose host does not send expires_at.
 * Anthropic is an exact TTL (5m, or 1h when the session wrote a 1h cache or the env asks for it).
 * OpenAI GPT-5.6+/GPT-6 is a 30 minute floor. Anything else is unknown unless
 * AI_STATUSLINE_CACHE_TTL sets an explicit duration. OpenAI stays a floor.
 */
export function providerDeadline(input: {
	provider: string;
	modelID: string;
	anchorMs: number;
	env: Record<string, string | undefined>;
	wrote1h?: boolean;
}): CacheDeadline | null {
	if (!Number.isFinite(input.anchorMs) || input.anchorMs <= 0) return null;
	const family = providerFamily(input.provider);
	const override = parseTtlMs(input.env.AI_STATUSLINE_CACHE_TTL);
	if (override != null) {
		const kind: CacheKind = family === "openai" || openAIFloorModel(input.modelID) ? "floor" : "exact";
		return { kind, expiresAt: input.anchorMs + override };
	}
	if (family === "anthropic") {
		const oneHour =
			input.wrote1h === true ||
			input.env.ENABLE_PROMPT_CACHING_1H === "1" ||
			input.env.CLAUDE_CODE_PROMPT_CACHE_TTL === "1h";
		const five = input.env.FORCE_PROMPT_CACHING_5M === "1" || input.env.CLAUDE_CODE_PROMPT_CACHE_TTL === "5m";
		const ttl = oneHour && !five ? 3_600_000 : 300_000;
		return { kind: "exact", expiresAt: input.anchorMs + ttl };
	}
	if ((family === "openai" || openAIFloorModel(input.modelID)) && openAIFloorModel(input.modelID)) {
		return { kind: "floor", expiresAt: input.anchorMs + 30 * 60_000 };
	}
	return null;
}

export function formatCacheSpan(remainingMs: number): string {
	const seconds = Math.max(0, Math.ceil(remainingMs / 1000));
	if (seconds >= 3600) {
		const hours = Math.floor(seconds / 3600);
		const minutes = Math.floor((seconds % 3600) / 60);
		return `${hours}h${String(minutes).padStart(2, "0")}`;
	}
	if (seconds >= 60) {
		const minutes = Math.floor(seconds / 60);
		const rest = seconds % 60;
		return `${minutes}m${String(rest).padStart(2, "0")}`;
	}
	return `${seconds}s`;
}

/** Empty when there is no deadline. Exact windows go cold; floors become "cache ?". */
export function formatCacheLabel(now: number, deadline: CacheDeadline | null, warm?: boolean): string {
	if (!deadline) return "";
	const remaining = deadline.expiresAt - now;
	if (deadline.kind === "floor") {
		if (remaining <= 0) return "cache ?";
		return `cache ≥${formatCacheSpan(remaining)}`;
	}
	if (warm === false || remaining <= 0) return "cache cold";
	return `cache ${formatCacheSpan(remaining)}`;
}

/**
 * True once, while the cache is still warm, the user has been idle long enough,
 * and the context is large enough that rewriting it cold would hurt.
 */
export function shouldIdleCompact(input: IdleCompactInput): boolean {
	if (!input.enabled || input.inFlight || input.composerDirty || input.alreadyFiredForWindow) return false;
	if (!input.deadline || input.idleSince == null) return false;
	if (input.contextTokens == null || input.contextTokens < input.minTokens) return false;
	if (input.now - input.idleSince < input.idleAfterMs) return false;
	const remaining = input.deadline.expiresAt - input.now;
	if (remaining <= 0 || remaining > input.marginMs) return false;
	return true;
}
