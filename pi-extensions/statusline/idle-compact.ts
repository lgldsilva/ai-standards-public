/**
 * Idle compaction for pi that reads the warm prompt cache.
 *
 * pi's own compaction sends a separate summarization request (its own system prompt,
 * the transcript flattened to text, caching off), so it pays full input price no
 * matter when it runs. Here the summary is a normal hidden turn instead: same system
 * prompt, tools and history, so the provider serves the context from cache. The turn's
 * answer then becomes the compaction through `session_before_compact`, keeping only
 * that answer.
 *
 * Fires once per user input, while the TUI is idle, inside the last
 * AI_STATUSLINE_CACHE_COMPACT_MARGIN seconds of the cache window, when the provider
 * policy allows it, the session is large enough for pi to compact, and the expected
 * saving is positive. Typing during the summary turn abandons it.
 */
import { SettingsManager, type ExtensionAPI, type ExtensionContext } from "@earendil-works/pi-coding-agent";
import {
	idleCompactConfig,
	idleCompactPolicy,
	idleCompactSaving,
	returnProbability,
	shouldIdleCompact,
	type CacheDeadline,
} from "../../statusline/cache-policy.ts";
import { checkpointFrom, COMPACTION_POINTER, REQUEST_TYPE, SUMMARY_PROMPT, type BranchEntry, type Checkpoint } from "./idle-checkpoint.ts";

/** Rough size of the checkpoint the summary turn writes, for the saving estimate. */
const SUMMARY_TOKENS = 2000;

type Phase = { kind: "idle" } | { kind: "summarizing" } | { kind: "compacting"; checkpoint: Checkpoint };

export function registerIdleCompact(pi: ExtensionAPI, deadlineOf: (ctx: ExtensionContext) => CacheDeadline | null): void {
	let phase: Phase = { kind: "idle" };
	let armed = false; // a user input happened since the last idle compaction
	let lastActivity = 0;
	let lastCtx: ExtensionContext | null = null;

	const notify = (ctx: ExtensionContext, text: string, level: "info" | "warning" = "info") => {
		try {
			if (ctx.hasUI) ctx.ui.notify(text, level);
		} catch {
			// UI is best-effort
		}
	};

	const ready = (ctx: ExtensionContext): boolean => {
		const model = ctx.model;
		if (!model || ctx.mode !== "tui" || !ctx.isIdle() || ctx.hasPendingMessages()) return false;
		const env = process.env;
		if (!idleCompactPolicy({ harness: "pi", provider: model.provider ?? "", modelID: model.id ?? "" }, env).enabled) {
			return false;
		}
		const cfg = idleCompactConfig(env);
		const tokens = ctx.getContextUsage()?.tokens ?? null;
		const deadline = deadlineOf(ctx);
		const due = shouldIdleCompact({
			enabled: cfg.enabled,
			now: Date.now(),
			idleSince: lastActivity > 0 ? lastActivity : null,
			idleAfterMs: cfg.idleAfterMs,
			deadline,
			marginMs: cfg.marginMs,
			contextTokens: tokens,
			minTokens: cfg.minTokens,
			inFlight: false,
			composerDirty: false,
			alreadyFiredForWindow: false,
		});
		if (!due || tokens == null) return false;
		// pi refuses to compact what fits in keepRecentTokens; the summary turn would be wasted.
		const keep = SettingsManager.create(ctx.cwd).getCompactionKeepRecentTokens(model);
		if (tokens <= keep) return false;
		const saving = idleCompactSaving({
			contextTokens: tokens,
			summaryTokens: SUMMARY_TOKENS,
			returnProbability: returnProbability(env),
			rates: model.cost,
		});
		return saving == null || saving > 0;
	};

	const tick = setInterval(() => {
		const ctx = lastCtx;
		if (!ctx || !armed || phase.kind !== "idle") return;
		try {
			if (!ready(ctx)) return;
			armed = false;
			phase = { kind: "summarizing" };
			notify(ctx, "Idle: summarizing while the prompt cache is warm, then compacting.");
			pi.sendMessage({ customType: REQUEST_TYPE, content: SUMMARY_PROMPT, display: false }, { triggerTurn: true });
		} catch {
			phase = { kind: "idle" };
		}
	}, 1000);
	tick.unref?.();

	pi.on("session_start", async (_e, ctx) => {
		lastCtx = ctx;
		phase = { kind: "idle" };
		armed = false;
		lastActivity = Date.now();
	});
	pi.on("input", async (_e, ctx) => {
		lastCtx = ctx;
		armed = true;
		lastActivity = Date.now();
		if (phase.kind === "summarizing") phase = { kind: "idle" }; // the user is back: keep the full context
	});
	pi.on("turn_end", async (_e, ctx) => {
		lastCtx = ctx;
		lastActivity = Date.now();
	});
	// The summary turn must not touch the workspace.
	pi.on("tool_call", async () =>
		phase.kind === "summarizing"
			? { block: true, reason: "Idle checkpoint turn: answer with text only, no tools." }
			: undefined,
	);
	pi.on("agent_end", async (_e, ctx) => {
		lastCtx = ctx;
		lastActivity = Date.now();
		if (phase.kind !== "summarizing") return;
		const checkpoint = checkpointFrom(ctx.sessionManager.getBranch() as readonly BranchEntry[]);
		if (!checkpoint) {
			phase = { kind: "idle" };
			notify(ctx, "Idle checkpoint did not finish cleanly; not compacting.", "warning");
			return;
		}
		phase = { kind: "compacting", checkpoint };
		ctx.compact({
			onComplete: () => {
				phase = { kind: "idle" };
			},
			onError: (error) => {
				phase = { kind: "idle" };
				notify(ctx, `Idle compaction failed: ${error.message}`, "warning");
			},
		});
	});
	pi.on("session_before_compact", async (event) => {
		if (phase.kind !== "compacting" || event.reason !== "manual") return undefined;
		return {
			compaction: {
				summary: COMPACTION_POINTER,
				firstKeptEntryId: phase.checkpoint.entryId,
				tokensBefore: event.preparation.tokensBefore,
				details: { source: REQUEST_TYPE },
			},
		};
	});
	pi.on("session_compact_failed", async () => {
		if (phase.kind === "compacting") phase = { kind: "idle" };
	});
}
