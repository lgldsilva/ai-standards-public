/**
 * ai-memory extension for pi — v2.
 *
 * Forwards pi lifecycle events to the self-hosted ai-memory server via the same
 * per-harness hook scripts the other agents use (claude-code, cursor, opencode,
 * …). Gives pi persistent cross-session memory + cross-agent handoff.
 *
 * Design:
 * - Thin wrapper: reuses ~/.local/share/ai-memory/hooks/pi/*.sh (which source
 *   ../_lib.sh for marker-file walk-up, TOML parse, auth, curl). One folder per
 *   agent is the ai-memory convention; ours is identical to opencode's except
 *   `agent=pi` in the query string.
 * - Fire-and-forget for POST-only events: never blocks the agent (mirrors the
 *   bash hooks' `|| true`). Swallows all spawn errors — memory must not break
 *   the agent.
 * - v2 handoff: session_start captures the session-start.sh stdout (the server
 *   GET /handoff cross-agent context) and before_agent_start injects it into
 *   the system prompt, so pi resumes with prior context — same UX Cursor/Claude
 *   get from their sessionStart hooks.
 *
 * Event → hook mapping (all 7 ai-memory lifecycle hooks covered):
 *   session_start          → session-start.sh      (POST + GET handoff, captured)
 *   before_agent_start     → user-prompt-submit.sh (POST prompt) + inject handoff
 *   tool_call              → pre-tool-use.sh       (snapshot before exec)
 *   tool_execution_end     → post-tool-use.sh      (result after exec)
 *   session_before_compact → pre-compact.sh
 *   agent_end              → stop.sh
 *   session_shutdown       → session-end.sh
 *
 * Hook scripts read a JSON payload from stdin with at minimum `{ "cwd": "..." }`
 * (the bash `_lib.sh` extracts cwd and walks up for a `.ai-memory.toml` marker).
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { spawn } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const HOOKS_DIR = join(homedir(), ".local/share/ai-memory/hooks/pi");
const HOOK_ENV = join(homedir(), ".local/share/ai-memory/hook.env");
/** Cap injected handoff to keep the system prompt bounded (server may return a lot). */
const HANDOFF_MAX_CHARS = 4000;

/** Parse `export KEY=value` lines from hook.env (kept out of settings.json on
 * purpose — see the file header). Returns the vars to inject into child envs. */
function loadHookEnv(): Record<string, string> {
	const env: Record<string, string> = {};
	if (!existsSync(HOOK_ENV)) return env;
	for (const line of readFileSync(HOOK_ENV, "utf8").split("\n")) {
		const m = line.match(/^\s*export\s+([A-Z_][A-Z0-9_]*)=(.*)$/);
		if (!m) continue;
		let v = m[2].trim();
		if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
			v = v.slice(1, -1);
		}
		env[m[1]] = v;
	}
	return env;
}

const HOOK_ENV_VARS = loadHookEnv();
const HAS_HOOKS = existsSync(HOOKS_DIR);
const cwdOf = (event: { cwd?: string }): string => event.cwd ?? process.cwd();

/** Spawn a hook with a JSON payload on stdin, discard stdout/stderr. Non-blocking, never throws. */
function fireHook(script: string, payload: object): void {
	if (!HAS_HOOKS) return;
	const path = join(HOOKS_DIR, `${script}.sh`);
	if (!existsSync(path)) return;
	try {
		const child = spawn(path, [], {
			stdio: ["pipe", "ignore", "ignore"],
			env: { ...process.env, ...HOOK_ENV_VARS },
		});
		child.stdin.end(JSON.stringify(payload));
		child.on("error", () => {
			/* swallow — memory must not break the agent */
		});
	} catch {
		/* swallow */
	}
}

/** Spawn a hook with a JSON payload on stdin, resolve with captured stdout.
 * Used by session_start to grab the GET /handoff text the script prints. */
function captureHook(script: string, payload: object): Promise<string> {
	return new Promise((resolve) => {
		if (!HAS_HOOKS) return resolve("");
		const path = join(HOOKS_DIR, `${script}.sh`);
		if (!existsSync(path)) return resolve("");
		try {
			const child = spawn(path, [], {
				stdio: ["pipe", "pipe", "ignore"],
				env: { ...process.env, ...HOOK_ENV_VARS },
			});
			let stdout = "";
			child.stdout.on("data", (d) => {
				stdout += d.toString();
			});
			child.on("error", () => resolve(""));
			child.on("close", () => resolve(stdout.trim()));
			child.stdin.end(JSON.stringify(payload));
		} catch {
			resolve("");
		}
	});
}

/** Handoff captured at session_start, awaited at before_agent_start. */
let handoffPromise: Promise<string> = Promise.resolve("");

export default function aiMemoryExtension(pi: ExtensionAPI): void {
	// session_start — POST + capture GET /handoff stdout in one shot (the script
	// does both; we just keep the stdout the fire-and-forget variant discards).
	pi.on("session_start", (event) => {
		const payload = {
			cwd: cwdOf(event),
			reason: event.reason,
			session_id: event.sessionId,
			agent: "pi",
		};
		handoffPromise = captureHook("session-start", payload);
	});

	// before_agent_start — fire user-prompt-submit AND inject the captured
	// handoff into the system prompt so pi resumes with prior cross-agent context.
	pi.on("before_agent_start", async (event) => {
		fireHook("user-prompt-submit", {
			cwd: cwdOf(event),
			prompt: event.prompt,
			agent: "pi",
		});

		let handoff = "";
		try {
			handoff = await handoffPromise;
		} catch {
			handoff = "";
		}
		// One-shot: clear so a subsequent /compact or session reuse doesn't re-inject.
		handoffPromise = Promise.resolve("");

		if (!handoff) return undefined;
		const trimmed = handoff.length > HANDOFF_MAX_CHARS
			? `${handoff.slice(0, HANDOFF_MAX_CHARS)}\n\n[…truncated, ${handoff.length - HANDOFF_MAX_CHARS} chars omitted…]`
			: handoff;
		return {
			systemPrompt: `${event.systemPrompt}\n\n## ai-memory cross-agent handoff\n\n${trimmed}`,
		};
	});

	// tool_call — snapshot BEFORE execution (toolName + input).
	pi.on("tool_call", (event) => {
		fireHook("pre-tool-use", {
			cwd: cwdOf(event),
			tool: event.toolName,
			input: event.input,
			agent: "pi",
		});
	});

	// tool_execution_end — result AFTER execution.
	pi.on("tool_execution_end", (event) => {
		fireHook("post-tool-use", {
			cwd: cwdOf(event),
			tool: (event as { toolName?: string }).toolName,
			output: (event as { output?: unknown }).output,
			agent: "pi",
		});
	});

	// session_before_compact — notify server before context is compacted.
	pi.on("session_before_compact", (event) => {
		fireHook("pre-compact", {
			cwd: cwdOf(event as { cwd?: string }),
			reason: (event as { reason?: string }).reason,
			agent: "pi",
		});
	});

	// agent_end — turn finished (maps to ai-memory's "stop" event).
	pi.on("agent_end", (event) => {
		fireHook("stop", { cwd: cwdOf(event), agent: "pi" });
	});

	// session_shutdown — session torn down (flush/cleanup on the server side).
	pi.on("session_shutdown", (event) => {
		fireHook("session-end", { cwd: cwdOf(event), agent: "pi" });
	});
}
