/**
 * When the prompt cache of a pi session expires.
 *
 * The cache lifetime restarts at each request that reads or writes it: an assistant
 * turn (its message timestamp is the request start) or one of pi's own cache-warming
 * refreshes (`usage` entries of kind `cache_warm`). Lifetimes come from the model's
 * `promptCache` tiers when pi knows them, otherwise from the shared provider table.
 */
import type { AssistantMessage } from "@earendil-works/pi-ai";
import type { ExtensionContext } from "@earendil-works/pi-coding-agent";
import { providerDeadline, providerFamily, type CacheDeadline } from "../../statusline/cache-policy.ts";

export interface CacheActivity {
	/** Epoch ms of the last request that touched the cache. */
	at: number;
	/** The newest cache write used 1h retention. */
	wrote1h: boolean;
}

interface BranchEntry {
	type: string;
	timestamp?: string;
	kind?: string;
	message?: { role?: string };
}

function entryTime(entry: BranchEntry): number {
	return entry.timestamp ? Date.parse(entry.timestamp) : Number.NaN;
}

export function lastCacheActivity(entries: readonly BranchEntry[]): CacheActivity | null {
	let at = 0;
	let wrote1h = false;
	for (const entry of entries) {
		if (entry.type === "message" && entry.message?.role === "assistant") {
			const message = entry.message as AssistantMessage;
			// A request the provider rejected or never processed did not touch the cache.
			const usage = message.usage;
			if (message.stopReason === "error" || !usage || usage.input + usage.cacheRead + usage.cacheWrite <= 0) continue;
			const start = typeof message.timestamp === "number" ? message.timestamp : entryTime(entry);
			if (!Number.isFinite(start) || start <= 0) continue;
			at = Math.max(at, start);
			if ((message.usage?.cacheWrite ?? 0) > 0) wrote1h = (message.usage?.cacheWrite1h ?? 0) > 0;
		} else if (entry.type === "usage" && entry.kind === "cache_warm") {
			const time = entryTime(entry);
			if (Number.isFinite(time)) at = Math.max(at, time);
		}
	}
	return at > 0 ? { at, wrote1h } : null;
}

export function piDeadline(ctx: ExtensionContext): CacheDeadline | null {
	const model = ctx.model;
	if (!model) return null;
	const last = lastCacheActivity(ctx.sessionManager.getBranch() as readonly BranchEntry[]);
	if (!last) return null;
	const cache = model.promptCache;
	if (!cache) {
		return providerDeadline({
			provider: model.provider ?? "",
			modelID: model.id ?? "",
			anchorMs: last.at,
			env: process.env,
			wrote1h: last.wrote1h,
		});
	}
	if (last.wrote1h) {
		const seconds = cache.long ?? 3600;
		return { kind: "exact", expiresAt: last.at + seconds * 1000 };
	}
	const seconds = process.env.PI_CACHE_RETENTION === "long" && cache.long != null ? cache.long : cache.short;
	if (seconds == null) return null;
	const kind = providerFamily(model.provider ?? "") === "openai" ? "floor" : "exact";
	return { kind, expiresAt: last.at + seconds * 1000 };
}
