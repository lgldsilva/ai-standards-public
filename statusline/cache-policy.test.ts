import test from "node:test";
import assert from "node:assert/strict";
import {
	formatCacheLabel,
	idleCompactConfig,
	idleCompactPolicy,
	idleCompactSaving,
	openAIFloorModel,
	providerDeadline,
	returnProbability,
	shouldIdleCompact,
	type CacheDeadline,
	type IdleCompactInput,
} from "./cache-policy.ts";

const ANCHOR = 1_700_000_000_000;

function compact(over: Partial<IdleCompactInput> = {}): IdleCompactInput {
	const deadline: CacheDeadline = { kind: "exact", expiresAt: ANCHOR + 200_000 };
	const now = deadline.expiresAt - 20_000;
	return {
		enabled: true,
		now,
		idleSince: now - 200_000,
		idleAfterMs: 180_000,
		deadline,
		marginMs: 45_000,
		contextTokens: 20_000,
		minTokens: 8000,
		inFlight: false,
		composerDirty: false,
		alreadyFiredForWindow: false,
		...over,
	};
}

test("anthropic defaults to a 5 minute exact window", () => {
	const deadline = providerDeadline({
		provider: "anthropic",
		modelID: "claude-sonnet",
		anchorMs: ANCHOR,
		env: {},
	});
	assert.deepEqual(deadline, { kind: "exact", expiresAt: ANCHOR + 300_000 });
});

test("anthropic 1h write and env override", () => {
	assert.equal(
		providerDeadline({
			provider: "claude",
			modelID: "opus",
			anchorMs: ANCHOR,
			env: {},
			wrote1h: true,
		})?.expiresAt,
		ANCHOR + 3_600_000,
	);
	assert.equal(
		providerDeadline({
			provider: "anthropic",
			modelID: "opus",
			anchorMs: ANCHOR,
			env: { FORCE_PROMPT_CACHING_5M: "1", ENABLE_PROMPT_CACHING_1H: "1" },
		})?.expiresAt,
		ANCHOR + 300_000,
	);
	assert.equal(
		providerDeadline({
			provider: "anthropic",
			modelID: "opus",
			anchorMs: ANCHOR,
			env: { AI_STATUSLINE_CACHE_TTL: "2h" },
		})?.expiresAt,
		ANCHOR + 7_200_000,
	);
});

test("chatgpt-plan codex is a 5 minute floor whatever the model", () => {
	for (const modelID of ["gpt-5.6-luna", "gpt-5.4"]) {
		assert.deepEqual(providerDeadline({ provider: "openai-codex", modelID, anchorMs: ANCHOR, env: {} }), {
			kind: "floor",
			expiresAt: ANCHOR + 5 * 60_000,
		});
	}
});

test("openai floor only for gpt-5.6 and gpt-6", () => {
	const floor = providerDeadline({
		provider: "openai",
		modelID: "gpt-5.6",
		anchorMs: ANCHOR,
		env: {},
	});
	assert.deepEqual(floor, { kind: "floor", expiresAt: ANCHOR + 30 * 60_000 });
	assert.equal(
		providerDeadline({ provider: "openai", modelID: "gpt-4.1", anchorMs: ANCHOR, env: {} }),
		null,
	);
	assert.equal(
		providerDeadline({ provider: "xai", modelID: "grok-4", anchorMs: ANCHOR, env: {} }),
		null,
	);
	assert.equal(
		providerDeadline({ provider: "google", modelID: "gemini-3", anchorMs: ANCHOR, env: {} }),
		null,
	);
});

test("format exact and floor labels", () => {
	const exact: CacheDeadline = { kind: "exact", expiresAt: ANCHOR + 242_000 };
	assert.equal(formatCacheLabel(ANCHOR, exact), "cache 4m02");
	assert.equal(formatCacheLabel(ANCHOR, exact, false), "cache cold");
	assert.equal(formatCacheLabel(exact.expiresAt, exact), "cache cold");
	const floor: CacheDeadline = { kind: "floor", expiresAt: ANCHOR + 12 * 60_000 };
	assert.equal(formatCacheLabel(ANCHOR, floor), "cache ≥12m00");
	assert.equal(formatCacheLabel(floor.expiresAt + 1, floor), "cache ?");
	assert.equal(formatCacheLabel(ANCHOR, null), "");
});

test("idle compact fires only inside the warm margin", () => {
	assert.equal(shouldIdleCompact(compact()), true);
	assert.equal(shouldIdleCompact(compact({ enabled: false })), false);
	assert.equal(shouldIdleCompact(compact({ inFlight: true })), false);
	assert.equal(shouldIdleCompact(compact({ composerDirty: true })), false);
	assert.equal(shouldIdleCompact(compact({ alreadyFiredForWindow: true })), false);
	assert.equal(shouldIdleCompact(compact({ deadline: null })), false);
	assert.equal(shouldIdleCompact(compact({ idleSince: null })), false);
	assert.equal(shouldIdleCompact(compact({ contextTokens: 100 })), false);
	assert.equal(shouldIdleCompact(compact({ contextTokens: null })), false);
	const deadline = compact().deadline!;
	assert.equal(shouldIdleCompact(compact({ now: deadline.expiresAt - 50_000 })), false);
	assert.equal(shouldIdleCompact(compact({ now: deadline.expiresAt })), false);
	assert.equal(shouldIdleCompact(compact({ now: compact().idleSince! + 1000 })), false);
});

test("idle compact config defaults and overrides", () => {
	assert.deepEqual(idleCompactConfig({}), {
		enabled: true,
		idleAfterMs: 180_000,
		marginMs: 45_000,
		minTokens: 8000,
	});
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT: "0" }).enabled, false);
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT: "off" }).enabled, false);
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT: "1" }).enabled, true);
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT: " On " }).enabled, true);
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT: "No" }).enabled, false);
	assert.equal(
		idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT_AFTER: "nope" }).idleAfterMs,
		180_000,
	);
});

test("openai floor models are gpt-5.6 and later, by version number", () => {
	for (const id of ["gpt-5.6", "gpt-5.6-terra", "gpt-5.10", "gpt-6", "gpt-6-luna", "gpt-6.1-sol", "openai/gpt-7"]) {
		assert.equal(openAIFloorModel(id), true, id);
	}
	for (const id of ["gpt-5", "gpt-5.5-pro", "gpt-5.1-codex", "gpt-4.1", "gpt-4o", "o3", "my-gpt-6"]) {
		assert.equal(openAIFloorModel(id), false, id);
	}
});

const ON = { AI_STATUSLINE_IDLE_COMPACT: "1" };

test("idle compact policy: on by default, then per harness and provider", () => {
	const pi = (provider: string, modelID: string, env: Record<string, string> = ON) =>
		idleCompactPolicy({ harness: "pi", provider, modelID }, env).enabled;
	assert.equal(pi("anthropic", "claude-haiku-5-5", {}), true);
	assert.equal(pi("anthropic", "claude-haiku-5-5", { AI_STATUSLINE_IDLE_COMPACT: "0" }), false);
	assert.equal(pi("anthropic", "claude-haiku-5-5"), true);
	assert.equal(pi("openai", "gpt-6.1-sol"), true);
	assert.equal(pi("openai", "gpt-5.5"), false);
	assert.equal(pi("openai-codex", "gpt-6.1-sol"), false);
	assert.equal(pi("deepseek", "deepseek-v4-pro"), false);
	assert.equal(pi("opencode-go", "deepseek-v4.1-flash"), false);
	assert.equal(pi("zai", "glm-5.3"), false);
	assert.equal(pi("kimi-coding", "k3"), false);
	assert.equal(
		idleCompactPolicy({ harness: "opencode", provider: "anthropic", modelID: "claude-sonnet-5-5" }, ON).enabled,
		false,
	);
});

test("idle compact provider list replaces the table", () => {
	const env = { ...ON, AI_STATUSLINE_IDLE_COMPACT_PROVIDERS: " zai , OpenAI-Codex" };
	const pi = (provider: string) => idleCompactPolicy({ harness: "pi", provider, modelID: "m" }, env);
	assert.equal(pi("zai").enabled, true);
	assert.equal(pi("openai-codex").enabled, true);
	assert.equal(pi("anthropic").enabled, false);
	assert.match(pi("anthropic").reason, /not listed/);
	assert.equal(
		idleCompactPolicy({ harness: "opencode", provider: "zai", modelID: "m" }, env).enabled,
		false,
		"the list never re-enables OpenCode",
	);
});

const SONNET = { input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75 };

test("idle compact saving: reads at 0.1x beat a 1.25x cold rewrite for large contexts", () => {
	const saving = idleCompactSaving({ contextTokens: 100_000, summaryTokens: 2000, returnProbability: 0.5, rates: SONNET });
	// avoided 0.5 * 100k * 3.75 = 187.5k; spent 100k * 0.3 + 2k * 15 = 60k → 127.5k / 1M
	assert.ok(Math.abs(saving! - 0.1275) < 1e-9);
	assert.ok(idleCompactSaving({ contextTokens: 5000, summaryTokens: 2000, returnProbability: 0.5, rates: SONNET })! < 0);
	assert.equal(idleCompactSaving({ contextTokens: 1, summaryTokens: 1, returnProbability: 1, rates: null }), null);
	assert.equal(
		idleCompactSaving({ contextTokens: 1, summaryTokens: 1, returnProbability: 1, rates: { ...SONNET, input: 0 } }),
		null,
	);
	// No published write rate: a cold resume costs at least plain input.
	const noWrite = idleCompactSaving({
		contextTokens: 100_000,
		summaryTokens: 0,
		returnProbability: 1,
		rates: { input: 1, output: 4, cacheRead: 0, cacheWrite: 0 },
	});
	assert.equal(noWrite, 0, "without a cache-read discount there is nothing to gain");
});

test("idle compact saving grows with context and return probability (property)", () => {
	let seed = 42;
	const rand = () => ((seed = (seed * 1_103_515_245 + 12_345) % 2 ** 31) / 2 ** 31);
	for (let i = 0; i < 500; i++) {
		const rates = { input: 0.1 + rand() * 10, output: rand() * 60, cacheRead: 0, cacheWrite: 0 };
		rates.cacheRead = rates.input * (0.02 + rand() * 0.2);
		rates.cacheWrite = rates.input * (1 + rand());
		const tokens = Math.floor(rand() * 400_000);
		const summary = Math.floor(rand() * 8000);
		const p = rand();
		const base = idleCompactSaving({ contextTokens: tokens, summaryTokens: summary, returnProbability: p, rates })!;
		const more = idleCompactSaving({ contextTokens: tokens + 10_000, summaryTokens: summary, returnProbability: p, rates })!;
		const likelier = idleCompactSaving({ contextTokens: tokens, summaryTokens: summary, returnProbability: Math.min(1, p + 0.1), rates })!;
		if (p * rates.cacheWrite > rates.cacheRead) assert.ok(more >= base - 1e-12);
		assert.ok(likelier >= base - 1e-12);
	}
});

test("return probability env is clamped to (0, 1]", () => {
	assert.equal(returnProbability({}), 0.5);
	assert.equal(returnProbability({ AI_STATUSLINE_IDLE_COMPACT_RETURN_P: "0.2" }), 0.2);
	assert.equal(returnProbability({ AI_STATUSLINE_IDLE_COMPACT_RETURN_P: "0" }), 0.5);
	assert.equal(returnProbability({ AI_STATUSLINE_IDLE_COMPACT_RETURN_P: "2" }), 0.5);
	assert.equal(returnProbability({ AI_STATUSLINE_IDLE_COMPACT_RETURN_P: "x" }), 0.5);
});

test("format spans in seconds, minutes and hours", () => {
	const at = (ms: number): CacheDeadline => ({ kind: "exact", expiresAt: ANCHOR + ms });
	assert.equal(formatCacheLabel(ANCHOR, at(42_000)), "cache 42s");
	assert.equal(formatCacheLabel(ANCHOR, at(3_660_000)), "cache 1h01");
	assert.equal(formatCacheLabel(ANCHOR, { kind: "floor", expiresAt: ANCHOR + 7_200_000 }), "cache ≥2h00");
});

test("negative or non-numeric thresholds fall back to defaults", () => {
	assert.equal(idleCompactConfig({ AI_STATUSLINE_CACHE_COMPACT_MARGIN: "-5" }).marginMs, 45_000);
	assert.equal(idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT_MIN_TOKENS: "0" }).minTokens, 0);
});
