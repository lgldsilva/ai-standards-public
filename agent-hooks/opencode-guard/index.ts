// OpenCode port of the Claude Code PreToolUse guard. OpenCode plugins cannot
// raise a permission prompt, so a git-hook bypass is denied (like Codex) by
// throwing, and the agent is told to ask the user. Rules: guard-hook-bypass.py.
import { fromOpencode, mightNeedGuard, runGuard } from "./guard-bridge.ts"

async function guard(tool: unknown, args: unknown): Promise<void> {
  if (!args || typeof args !== "object") return
  const payload = fromOpencode(String(tool ?? ""), args as Record<string, unknown>)
  if (!payload || !mightNeedGuard(payload)) return
  const reason = await runGuard(payload, undefined, { deny: true })
  if (reason) throw new Error(reason)
}

// Plain object: the 2.x loader schema-validates `default` (same shape as rtk.ts).
const AiStandardsGuard = {
  id: "ai-standards.guard-hook-bypass",
  // OpenCode 2.x: `{tool, input, ...}`.
  async setup(ctx: any) {
    await ctx?.tool?.hook?.("execute.before", (e: any) => guard(e?.tool, e?.input))
  },
  // OpenCode 1.x: (input {tool}, output {args}).
  async server() {
    return { "tool.execute.before": (input: any, output: any) => guard(input?.tool, output?.args) }
  },
}

export default AiStandardsGuard
