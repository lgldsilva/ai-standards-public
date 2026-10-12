/**
 * statusline extension for pi — same status line as Claude/Grok/Copilot/Kimi.
 *
 * pi has no "run a command" status line setting, only the extension footer API.
 * This extension bridges it: it builds a Claude Code statusLine JSON payload from
 * the extension context, pipes it to the managed script that sync-agents.sh
 * deploys to ~/.pi/agent/statusline-command.sh, and renders the script output
 * as the footer. Single source for the look stays statusline/statusline-command.sh.
 *
 * Design:
 * - render() is synchronous, the script is not: the footer shows the last good
 *   output and a refresh is kicked off on session/turn/model events.
 * - Runs are serialized (one in flight, latest payload wins) and time-boxed, so a
 *   slow `git status` never stacks processes or blocks the TUI.
 * - The footer is only replaced after the first successful run; if the script is
 *   missing or keeps failing (non-zero exit, timeout) pi keeps its default footer.
 *   After that, a failed run keeps the last good line.
 * - The footer width goes to the script as AI_STATUSLINE_COLUMNS (minus room for the
 *   cache countdown appended here). When the line does not fit, the script returns two
 *   (where / metrics); a width change re-runs it.
 * - Statuses other extensions set via ctx.ui.setStatus() are kept on the line after,
 *   since replacing the footer would otherwise hide them.
 * - Passive usage: rate-limit headers of each provider response
 *   (after_provider_response) go to `ai-usage ingest <id>`, so the shared usage
 *   cache stays fresh without polling. Fire-and-forget, never blocks the turn.
 * - The selected model's price (`🏷 $0.30/$1.20`, USD per 1M tokens) is a status
 *   on the 2nd line, set on session start and model change; cleared when unknown or free.
 */
import type { AssistantMessage } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth } from "@earendil-works/pi-tui";
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { readdir, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import {
	formatCacheLabel,
	idleCompactConfig,
	providerFamily,
	shouldIdleCompact,
	type CacheDeadline,
} from "./cache-policy.ts";
import { formatModelPrice } from "./price-format.ts";
import { scriptColumns, scriptLines } from "./script-lines.ts";

const SCRIPT = join(homedir(), ".pi/agent/statusline-command.sh");
export const USAGE_BIN = join(
	process.env.AI_STANDARDS_HOME || join(homedir(), ".config/ai-standards"),
	"statusline/usage/ai-usage",
);
const TIMEOUT_MS = 2000;
const RATE_LIMIT_HEADER = /^(anthropic-ratelimit-|x-codex-|x-ratelimit-|ratelimit-)/;
const PROVIDER_ID = /^[a-z0-9_-]+$/;
/** A failed route → id lookup is retried after this, not for the whole session. */
const RESOLVE_RETRY_MS = 60_000;
/** Re-render after a cold usage cache, and the periodic re-render for quota/resets. */
const FOLLOW_UP_MS = 6_000;
const TICK_MS = 60_000;
const PRICE_STATUS = "ai-standards-price";


/** Route of the active model: the fields `ai-usage resolve` reads. No credentials. */
interface Route {
	provider?: string;
	base_url?: string;
	auth?: "oauth" | "api_key";
}

function routeOf(ctx: ExtensionContext): Route {
	const model = ctx.model;
	let auth: Route["auth"];
	if (model) {
		try {
			auth = ctx.modelRegistry.isUsingOAuth(model) ? "oauth" : "api_key";
		} catch {
			auth = undefined;
		}
	}
	return { provider: model?.provider, base_url: model?.baseUrl, auth };
}

function assistantCache(ctx: ExtensionContext): { at: number; wrote1h: boolean } | null {
	let found: { at: number; wrote1h: boolean } | null = null;
	for (const e of ctx.sessionManager.getBranch()) {
		if (e.type !== "message" || e.message.role !== "assistant") continue;
		const at = Date.parse(e.timestamp);
		if (!Number.isFinite(at)) continue;
		const wrote1h = ((e.message as AssistantMessage).usage?.cacheWrite1h ?? 0) > 0;
		found = { at, wrote1h };
	}
	return found;
}

/** Lifetime from the model's promptCache tier. A 1h Anthropic write wins over the short tier. */
function piDeadline(ctx: ExtensionContext): CacheDeadline | null {
	const model = ctx.model;
	const cache = model?.promptCache;
	const last = assistantCache(ctx);
	if (!cache || !last) return null;
	if (last.wrote1h) {
		const seconds = cache.long ?? 3600;
		return { kind: "exact", expiresAt: last.at + seconds * 1000 };
	}
	const seconds = process.env.PI_CACHE_RETENTION === "long" && cache.long != null ? cache.long : cache.short;
	if (seconds == null) return null;
	const kind = providerFamily(model?.provider ?? "") === "openai" ? "floor" : "exact";
	return { kind, expiresAt: last.at + seconds * 1000 };
}

function buildPayload(ctx: ExtensionContext): Record<string, unknown> {
	let input = 0;
	let output = 0;
	let cost = 0;
	for (const e of ctx.sessionManager.getBranch()) {
		if (e.type === "message" && e.message.role === "assistant") {
			const m = e.message as AssistantMessage;
			input += m.usage.input;
			output += m.usage.output;
			cost += m.usage.cost.total;
		}
	}
	const usage = ctx.getContextUsage();
	const route = routeOf(ctx);
	const deadline = piDeadline(ctx);
	return {
		harness: "pi",
		cwd: ctx.cwd,
		workspace: { current_dir: ctx.cwd },
		model: {
			id: ctx.model?.id ?? null,
			display_name: ctx.model?.name ?? ctx.model?.id ?? null,
			provider: route.provider,
			base_url: route.base_url,
		},
		auth: route.auth,
		context_window: {
			context_window_size: usage?.contextWindow ?? null,
			used_percentage: usage?.percent ?? null,
			context_tokens: usage?.tokens ?? null,
			total_input_tokens: input,
			total_output_tokens: output,
		},
		cost: { total_cost_usd: cost },
		...(deadline
			? {
					prompt_cache: {
						expires_at: Math.floor(deadline.expiresAt / 1000),
						warm: deadline.expiresAt > Date.now(),
						floor: deadline.kind === "floor",
						display: "extension",
					},
				}
			: {}),
	};
}

/** spawn that reports failure as null instead of throwing (e.g. bash missing). */
function trySpawn(cmd: string, args: string[], cwd?: string, env?: NodeJS.ProcessEnv) {
	try {
		return spawn(cmd, args, { cwd, env, stdio: ["pipe", "pipe", "ignore"] });
	} catch {
		return null;
	}
}

/**
 * Runs cmd with `input` on stdin. Resolves stdout on exit 0, null on any failure
 * or after TIMEOUT_MS (the child is SIGKILLed). Never rejects.
 */
export function runProcess(
	cmd: string,
	args: string[],
	input: string,
	cwd?: string,
	env?: NodeJS.ProcessEnv,
): Promise<string | null> {
	return new Promise((resolve) => {
		let out = "";
		let done = false;
		const finish = (v: string | null) => {
			if (!done) {
				done = true;
				resolve(v);
			}
		};
		const child = trySpawn(cmd, args, cwd, env);
		if (!child) return finish(null);
		const timer = setTimeout(() => {
			child.kill("SIGKILL");
			finish(null);
		}, TIMEOUT_MS);
		child.stdout.setEncoding("utf8");
		child.stdout.on("data", (chunk: string) => {
			out += chunk;
		});
		child.on("error", () => {
			clearTimeout(timer);
			finish(null);
		});
		child.on("close", (code) => {
			clearTimeout(timer);
			finish(code === 0 ? out : null);
		});
		child.stdin.on("error", () => {});
		child.stdin.end(input);
	});
}

function runScript(payload: Record<string, unknown>, cwd: string, width: number): Promise<string | null> {
	const env = { ...process.env, AI_STATUSLINE_COLUMNS: scriptColumns(width) };
	return runProcess("bash", [SCRIPT], JSON.stringify(payload), cwd, env).then(scriptLines);
}

/** Keeps only rate-limit headers (keys lowercased, string values). */
export function filterRateLimitHeaders(headers: Record<string, unknown>): Record<string, string> {
	const kept: Record<string, string> = {};
	for (const [name, value] of Object.entries(headers)) {
		const key = name.toLowerCase();
		if (typeof value === "string" && RATE_LIMIT_HEADER.test(key)) kept[key] = value;
	}
	return kept;
}

/** Same resolution as ai-usage's usage_cache_dir (statusline/usage/lib/common.sh). */
export function usageCacheDir(): string {
	return (
		process.env.AI_USAGE_CACHE_DIR ||
		join(process.env.XDG_CACHE_HOME || join(homedir(), ".cache"), "ai-standards", "usage")
	);
}

/**
 * Fingerprint of the id's cache files (`<id>.json`, `<id>@<tag>.json`): count, newest
 * mtime and total size. Changes whenever ingest writes one; "" when there is none.
 */
export async function cacheStamp(id: string): Promise<string> {
	const dir = usageCacheDir();
	let names: string[];
	try {
		names = await readdir(dir);
	} catch {
		return "";
	}
	let count = 0;
	let newest = 0;
	let size = 0;
	for (const name of names) {
		const mine = name === `${id}.json` || (name.startsWith(`${id}@`) && name.endsWith(".json"));
		if (!mine) continue;
		try {
			const st = await stat(join(dir, name));
			count++;
			newest = Math.max(newest, st.mtimeMs);
			size += st.size;
		} catch {
			// removed between readdir and stat: not part of the stamp
		}
	}
	return count === 0 ? "" : `${count}:${newest}:${size}`;
}

/** Runs `ai-usage ingest`; true only when the id's cache files changed while it ran. */
async function ingestChangedCache(id: string, headersJson: string): Promise<boolean> {
	const before = await cacheStamp(id);
	await runProcess("bash", [USAGE_BIN, "ingest", id], headersJson);
	return (await cacheStamp(id)) !== before;
}

export default function (pi: ExtensionAPI) {
	if (!existsSync(SCRIPT)) return; // not deployed yet → keep pi's default footer

	let cached: string | null = null;
	let inFlight = false;
	let pending: ExtensionContext | null = null;
	let requestRender: (() => void) | null = null;
	let installed = false;
	let footerWidth = 0;
	let lastCtx: ExtensionContext | null = null;

	// ctx.hasUI is a getter that throws once the session is gone. In print mode
	// (`pi -p`) the session ends before the async script run resolves, so the
	// check must happen synchronously at event time and never be allowed to throw.
	const hasUI = (ctx: ExtensionContext): boolean => {
		try {
			return ctx.hasUI;
		} catch {
			return false;
		}
	};

	// Selected model price, shown as an extension status (2nd footer line). undefined clears it.
	const showPrice = (ctx: ExtensionContext) => {
		if (!hasUI(ctx)) return;
		try {
			ctx.ui.setStatus(PRICE_STATUS, formatModelPrice(ctx.model?.cost) || undefined);
		} catch {
			// stale context: the price line is optional, never disturb the session
		}
	};

	const refresh = (ctx: ExtensionContext) => {
		if (!hasUI(ctx)) return; // print/RPC mode: no footer to draw, no script to run
		if (inFlight) {
			pending = ctx;
			return;
		}
		inFlight = true;
		void runScript(buildPayload(ctx), ctx.cwd, footerWidth).then((line) => {
			inFlight = false;
			if (line !== null && line !== cached) {
				cached = line;
				install(ctx); // only after a good run: until then pi keeps its default footer
				requestRender?.();
			}
			const next = pending;
			pending = null;
			if (next) refresh(next);
		});
	};

	const install = (ctx: ExtensionContext) => {
		if (installed || !hasUI(ctx)) return;
		installed = true;
		ctx.ui.setFooter((tui, _theme, footerData) => {
			requestRender = () => tui.requestRender();
			const unsub = footerData.onBranchChange(() => refresh(ctx));
			return {
				dispose: () => {
					unsub();
					requestRender = null;
				},
				invalidate() {},
				render(width: number): string[] {
					if (width !== footerWidth) {
						footerWidth = width;
						// The script lays out for the width it was given: re-run it outside render.
						const ctx = lastCtx;
						if (ctx) setTimeout(() => refresh(ctx), 0);
					}
					let label = "";
					try {
						if (lastCtx) label = formatCacheLabel(Date.now(), piDeadline(lastCtx));
					} catch {
						label = "";
					}
					const suffix = label ? `  \x1b[38;5;244m${label}\x1b[0m` : "";
					const script = (cached ?? "").split("\n");
					script[script.length - 1] += suffix;
					const lines = script.map((l) => truncateToWidth(l, width));
					const statuses = [...footerData.getExtensionStatuses().values()].filter(Boolean);
					if (statuses.length > 0) lines.push(truncateToWidth(statuses.join(" "), width));
					return lines;
				},
			};
		});
	};

	// Passive usage. The provider id comes from `ai-usage resolve` (single alias table),
	// cached per route. At most one `ingest` in flight per id; while one runs, only the
	// latest headers are kept and sent next. Ingest does not need UI: the cache is shared
	// with the other harnesses' statuslines, so it is written in print mode too.
	const usageReady = existsSync(USAGE_BIN);
	const routeIds = new Map<string, string>(); // non-null ids only: cached for the session
	const routeMiss = new Map<string, number>(); // route → Date.now() of a failed lookup
	const resolving = new Map<string, Promise<string | null>>(); // in-flight lookups, deduped
	const ingesting = new Set<string>();
	const ingestNext = new Map<string, string>();

	const resolveId = (route: Route): Promise<string | null> => {
		const key = JSON.stringify([route.provider ?? null, route.base_url ?? null, route.auth ?? null]);
		const known = routeIds.get(key);
		if (known) return Promise.resolve(known);
		const running = resolving.get(key);
		if (running) return running;
		const missedAt = routeMiss.get(key);
		if (missedAt !== undefined && Date.now() - missedAt < RESOLVE_RETRY_MS) return Promise.resolve(null);
		const payload = {
			harness: "pi",
			model: { provider: route.provider, base_url: route.base_url },
			auth: route.auth,
		};
		const lookup = runProcess("bash", [USAGE_BIN, "resolve", "--harness", "pi"], JSON.stringify(payload)).then(
			(out) => {
				const v = out?.trim() ?? "";
				const id = PROVIDER_ID.test(v) ? v : null;
				resolving.delete(key);
				if (id) {
					routeIds.set(key, id);
					routeMiss.delete(key);
				} else {
					routeMiss.set(key, Date.now()); // timeout or unmapped route: retry after the cooldown
				}
				return id;
			},
		);
		resolving.set(key, lookup);
		return lookup;
	};

	const ingest = (id: string, headersJson: string, ctx: ExtensionContext): void => {
		if (ingesting.has(id)) {
			ingestNext.set(id, headersJson);
			return;
		}
		ingesting.add(id);
		void ingestChangedCache(id, headersJson)
			.catch(() => false)
			.then((changed) => {
				ingesting.delete(id);
				const next = ingestNext.get(id);
				ingestNext.delete(id);
				// Redraw only if the cache changed: ingest exits 0 without writing when the provider has no headers.jq.
				if (changed) refresh(ctx);
				if (next !== undefined) ingest(id, next, ctx);
			})
			.catch(() => {});
	};

	// A cold usage cache only starts ai-usage's background fetch, so the first draw has
	// no quota: look again shortly, then periodically so balances/resets stay current.
	let lastActivity = 0;
	let compacting = false;
	let firedForExpiry = 0;
	let followUp: ReturnType<typeof setTimeout> | undefined;
	const refreshSoon = (ctx: ExtensionContext) => {
		lastCtx = ctx;
		refresh(ctx);
		if (followUp) clearTimeout(followUp);
		followUp = setTimeout(() => {
			followUp = undefined;
			if (lastCtx) refresh(lastCtx);
		}, FOLLOW_UP_MS);
		followUp.unref?.();
	};
	const ticker = setInterval(() => {
		if (lastCtx) refresh(lastCtx);
	}, TICK_MS);
	ticker.unref?.();

	const noteActivity = (at = Date.now()) => {
		if (at > lastActivity) lastActivity = at;
	};
	// Redraws the countdown without re-running the script, and may compact once per warm window.
	const cacheTick = setInterval(() => {
		if (requestRender) requestRender();
		const ctx = lastCtx;
		if (!ctx || compacting) return;
		try {
			if (ctx.mode !== "tui" || !ctx.isIdle() || ctx.hasPendingMessages()) return;
			const deadline = piDeadline(ctx);
			const cfg = idleCompactConfig(process.env);
			if (
				!shouldIdleCompact({
					enabled: cfg.enabled,
					now: Date.now(),
					idleSince: lastActivity > 0 ? lastActivity : null,
					idleAfterMs: cfg.idleAfterMs,
					deadline,
					marginMs: cfg.marginMs,
					contextTokens: ctx.getContextUsage()?.tokens ?? null,
					minTokens: cfg.minTokens,
					inFlight: false,
					composerDirty: false,
					alreadyFiredForWindow: deadline != null && firedForExpiry === deadline.expiresAt,
				})
			) {
				return;
			}
			compacting = true;
			firedForExpiry = deadline!.expiresAt;
			ctx.compact({
				onComplete: () => {
					compacting = false;
				},
				onError: () => {
					compacting = false;
				},
			});
		} catch {
			compacting = false;
		}
	}, 1000);
	cacheTick.unref?.();

	pi.on("session_start", async (_e, ctx) => {
		lastCtx = ctx;
		noteActivity(assistantCache(ctx)?.at ?? Date.now());
		showPrice(ctx);
		refreshSoon(ctx);
	});
	pi.on("input", () => {
		noteActivity();
	});
	pi.on("model_select", async (_e, ctx) => {
		showPrice(ctx);
		refreshSoon(ctx);
	});
	for (const ev of ["turn_end", "agent_end", "session_compact"] as const) {
		pi.on(ev, async (_e, ctx) => {
			lastCtx = ctx;
			if (ev !== "session_compact") noteActivity();
			else compacting = false;
			refresh(ctx);
		});
	}
	pi.on("session_compact_failed", async (_e, ctx) => {
		compacting = false;
		lastCtx = ctx;
		refresh(ctx);
	});

	// Sync handler on purpose: pi awaits each handler before the provider stream is
	// consumed, so nothing here may wait on a process.
	pi.on("after_provider_response", (event, ctx) => {
		if (!usageReady) return;
		try {
			const headers = filterRateLimitHeaders(event.headers ?? {});
			if (Object.keys(headers).length === 0) return;
			const route = routeOf(ctx); // read now: the model may change before resolve returns
			resolveId(route)
				.then((id) => {
					if (id) ingest(id, JSON.stringify(headers), ctx);
				})
				.catch(() => {});
		} catch {
			// passive usage is best-effort; never disturb the turn
		}
	});
}
