// pi port of the Claude Code PreToolUse guard: a git-hook bypass (--no-verify,
// AI_STANDARDS_SKIP, core.hooksPath, ALLOW_SKIP in standards.env) needs the
// human (core/30 §7). Interactive: confirm prompt. Headless (-p, subagents):
// blocked, and the agent is told to ask the user. Rules: guard-hook-bypass.py.
import type { ExtensionAPI, ToolCallEvent } from "@earendil-works/pi-coding-agent"
import { fromPi, mightNeedGuard, runGuard } from "./guard-bridge.ts"

export default function (pi: ExtensionAPI) {
  pi.on("tool_call", async (event: ToolCallEvent, ctx) => {
    const payload = fromPi(event.toolName, event.input as Record<string, unknown>)
    if (!payload || !mightNeedGuard(payload)) return
    const reason = await runGuard(payload)
    if (!reason) return
    if (ctx.hasUI && (await ctx.ui.confirm("ai-standards: git hook bypass", `${reason}\n\nAllow this call?`))) return
    return { block: true, reason }
  })
}
