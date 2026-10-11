import test from "node:test";
import assert from "node:assert/strict";
import {
	formatCacheLabel,
	idleCompactConfig,
	providerDeadline,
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
	assert.equal(
		idleCompactConfig({ AI_STATUSLINE_IDLE_COMPACT_AFTER: "nope" }).idleAfterMs,
		180_000,
	);
});
