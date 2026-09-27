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
 * - Statuses other extensions set via ctx.ui.setStatus() are kept on a 2nd line,
 *   since replacing the footer would otherwise hide them.
 */
import type { AssistantMessage } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth } from "@earendil-works/pi-tui";
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const SCRIPT = join(homedir(), ".pi/agent/statusline-command.sh");
const TIMEOUT_MS = 2000;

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
	return {
		cwd: ctx.cwd,
		workspace: { current_dir: ctx.cwd },
		model: { id: ctx.model?.id ?? null, display_name: ctx.model?.name ?? ctx.model?.id ?? null },
		context_window: {
			context_window_size: usage?.contextWindow ?? null,
			used_percentage: usage?.percent ?? null,
			context_tokens: usage?.tokens ?? null,
			total_input_tokens: input,
			total_output_tokens: output,
		},
		cost: { total_cost_usd: cost },
	};
}

function runScript(payload: Record<string, unknown>, cwd: string): Promise<string | null> {
	return new Promise((resolve) => {
		let out = "";
		let done = false;
		const finish = (v: string | null) => {
			if (!done) {
				done = true;
				resolve(v);
			}
		};
		let child;
		try {
			child = spawn("bash", [SCRIPT], { cwd, stdio: ["pipe", "pipe", "ignore"] });
		} catch {
			finish(null);
			return;
		}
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
			const line = out.split("\n")[0]?.trimEnd() ?? "";
			finish(code === 0 && line.length > 0 ? line : null);
		});
		child.stdin.on("error", () => {});
		child.stdin.end(JSON.stringify(payload));
	});
}

export default function (pi: ExtensionAPI) {
	if (!existsSync(SCRIPT)) return; // not deployed yet → keep pi's default footer

	let cached: string | null = null;
	let inFlight = false;
	let pending: ExtensionContext | null = null;
	let requestRender: (() => void) | null = null;
	let installed = false;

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

	const refresh = (ctx: ExtensionContext) => {
		if (!hasUI(ctx)) return; // print/RPC mode: no footer to draw, no script to run
		if (inFlight) {
			pending = ctx;
			return;
		}
		inFlight = true;
		void runScript(buildPayload(ctx), ctx.cwd).then((line) => {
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
					const lines = [truncateToWidth(cached ?? "", width)];
					const statuses = [...footerData.getExtensionStatuses().values()].filter(Boolean);
					if (statuses.length > 0) lines.push(truncateToWidth(statuses.join(" "), width));
					return lines;
				},
			};
		});
	};

	pi.on("session_start", async (_e, ctx) => refresh(ctx));
	for (const ev of ["turn_end", "agent_end", "model_select", "session_compact"] as const) {
		pi.on(ev, async (_e, ctx) => refresh(ctx));
	}
}
