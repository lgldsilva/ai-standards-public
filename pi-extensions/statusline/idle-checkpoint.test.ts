import test from "node:test";
import assert from "node:assert/strict";
import { checkpointFrom, type BranchEntry } from "./idle-checkpoint.ts";
import { lastCacheActivity } from "./cache-window.ts";

const assistant = (id: string, content: unknown[], stopReason = "stop", extra: Record<string, unknown> = {}): BranchEntry =>
	({ id, type: "message", message: { role: "assistant", content, stopReason, ...extra } }) as unknown as BranchEntry;

test("checkpoint is the text of the last assistant message", () => {
	const entries = [
		assistant("a1", [{ type: "text", text: "old" }]),
		{ id: "c1", type: "custom_message" },
		assistant("a2", [{ type: "thinking", thinking: "…" }, { type: "text", text: " ## Goal\nx " }]),
	];
	assert.deepEqual(checkpointFrom(entries), { entryId: "a2", text: "## Goal\nx" });
});

test("no checkpoint when the turn was aborted, errored, empty, or called a tool", () => {
	assert.equal(checkpointFrom([assistant("a", [{ type: "text", text: "x" }], "aborted")]), null);
	assert.equal(checkpointFrom([assistant("a", [{ type: "text", text: "x" }], "error")]), null);
	assert.equal(checkpointFrom([assistant("a", [{ type: "text", text: "  " }])]), null);
	assert.equal(
		checkpointFrom([assistant("a", [{ type: "text", text: "x" }, { type: "toolCall", id: "t", name: "bash" }], "toolUse")]),
		null,
	);
	assert.equal(checkpointFrom([]), null);
});

test("cache activity anchors on the request start and on pi cache-warm refreshes", () => {
	const t0 = Date.parse("2026-10-11T10:00:00Z");
	const entries = [
		{
			id: "a",
			type: "message",
			timestamp: "2026-10-11T10:02:00Z",
			message: { role: "assistant", timestamp: t0, usage: { input: 5, cacheRead: 0, cacheWrite: 10, cacheWrite1h: 10 } },
		},
		{ id: "u", type: "usage", kind: "cache_warm", timestamp: "2026-10-11T10:04:30Z" },
		{ id: "x", type: "usage", kind: "other", timestamp: "2026-10-11T11:00:00Z" },
	];
	assert.deepEqual(lastCacheActivity(entries), { at: t0 + 270_000, wrote1h: true });
	// A later read-only turn keeps the newest write's tier.
	entries.push({
		id: "b",
		type: "message",
		timestamp: "2026-10-11T10:06:00Z",
		message: { role: "assistant", timestamp: t0 + 300_000, usage: { input: 1, cacheWrite: 0, cacheRead: 99 } },
	});
	assert.deepEqual(lastCacheActivity(entries), { at: t0 + 300_000, wrote1h: true });
	// A rejected request (403, overload) never reached the cache.
	entries.push({
		id: "e",
		type: "message",
		timestamp: "2026-10-11T10:09:00Z",
		message: { role: "assistant", stopReason: "error", timestamp: t0 + 540_000, usage: { input: 0, cacheRead: 0, cacheWrite: 0 } },
	});
	assert.deepEqual(lastCacheActivity(entries), { at: t0 + 300_000, wrote1h: true });
	assert.equal(lastCacheActivity([]), null);
});

import { piDeadline } from "./cache-window.ts";

const T0 = Date.parse("2026-10-11T10:00:00Z");
const turn = (usage: Record<string, number>) => ({
	id: "a",
	type: "message",
	timestamp: "2026-10-11T10:00:30Z",
	message: { role: "assistant", stopReason: "stop", timestamp: T0, usage: { input: 10, cacheRead: 0, cacheWrite: 0, ...usage } },
});
const ctxWith = (model: unknown, entries: unknown[]) =>
	({ model, sessionManager: { getBranch: () => entries } }) as unknown as Parameters<typeof piDeadline>[0];

test("pi deadline uses the model's promptCache tiers", () => {
	const claude = { provider: "anthropic", id: "claude-haiku-5-5", promptCache: { short: 300, long: 3600 } };
	assert.deepEqual(piDeadline(ctxWith(claude, [turn({})])), { kind: "exact", expiresAt: T0 + 300_000 });
	assert.deepEqual(piDeadline(ctxWith(claude, [turn({ cacheWrite: 50, cacheWrite1h: 50 })])), {
		kind: "exact",
		expiresAt: T0 + 3_600_000,
	});
	const saved = process.env.PI_CACHE_RETENTION;
	process.env.PI_CACHE_RETENTION = "long";
	try {
		assert.equal(piDeadline(ctxWith(claude, [turn({})]))?.expiresAt, T0 + 3_600_000);
		const openai = { provider: "openai", id: "x", promptCache: { short: 600, long: 86_400 } };
		assert.deepEqual(piDeadline(ctxWith(openai, [turn({})])), { kind: "floor", expiresAt: T0 + 86_400_000 });
	} finally {
		if (saved === undefined) delete process.env.PI_CACHE_RETENTION;
		else process.env.PI_CACHE_RETENTION = saved;
	}
	assert.equal(piDeadline(ctxWith({ provider: "x", id: "y", promptCache: { long: 10 } }, [turn({})])), null);
});

test("pi deadline falls back to the provider table, and needs a model and activity", () => {
	assert.deepEqual(piDeadline(ctxWith({ provider: "openai", id: "gpt-6-luna" }, [turn({})])), {
		kind: "floor",
		expiresAt: T0 + 30 * 60_000,
	});
	assert.equal(piDeadline(ctxWith({ provider: "opencode-go", id: "deepseek-v4.1-flash" }, [turn({})])), null);
	assert.equal(piDeadline(ctxWith(undefined, [turn({})])), null);
	assert.equal(piDeadline(ctxWith({ provider: "anthropic", id: "c", promptCache: { short: 300 } }, [])), null);
});

test("checkpoint skips non-assistant entries and ignores non-text parts", () => {
	assert.equal(checkpointFrom([{ id: "u", type: "message", message: { role: "user" } }]), null);
	assert.equal(checkpointFrom([assistant("a", [{ type: "thinking", thinking: "only" }])]), null);
});

test("cache activity falls back to the entry time and skips unusable entries", () => {
	const usage = { input: 1, cacheRead: 0, cacheWrite: 0 };
	const at = Date.parse("2026-10-11T10:00:30Z");
	assert.deepEqual(
		lastCacheActivity([
			{ id: "a", type: "message", timestamp: "2026-10-11T10:00:30Z", message: { role: "assistant", usage } },
			{ id: "b", type: "message", message: { role: "assistant", usage } },
			{ id: "c", type: "message", timestamp: "2026-10-11T11:00:00Z", message: { role: "assistant" } },
			{ id: "d", type: "usage", kind: "cache_warm" },
			{ id: "e", type: "message", timestamp: "2026-10-11T12:00:00Z", message: { role: "user" } },
		] as never),
		{ at, wrote1h: false },
	);
	assert.equal(piDeadline(ctxWith({}, [turn({})])), null, "no provider or id");
});
