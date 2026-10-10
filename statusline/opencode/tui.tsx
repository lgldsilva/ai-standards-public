/** @jsxImportSource @opentui/solid */

import { Plugin } from "@opencode/plugin/tui"
import { readFileSync } from "node:fs"
import { join } from "node:path"

function cacheTTL(): string {
  const value =
    process.env.AI_STATUSLINE_CACHE_TTL ||
    (process.env.FORCE_PROMPT_CACHING_5M === "1"
      ? "5m"
      : process.env.CLAUDE_CODE_PROMPT_CACHE_TTL === "5m" ||
          process.env.CLAUDE_CODE_PROMPT_CACHE_TTL === "1h"
        ? process.env.CLAUDE_CODE_PROMPT_CACHE_TTL
        : process.env.ENABLE_PROMPT_CACHING_1H === "1"
          ? "1h"
          : "")
  return /^\d+[smhd]$/.test(value) ? value : ""
}

function cavemanBadge(): string {
  const home = process.env.HOME
  if (!home) return ""
  try {
    const mode = readFileSync(join(home, ".config/opencode/.caveman-active"), "utf8")
      .slice(0, 64)
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9-]/g, "")
    if (!mode || mode === "off") return ""
    return mode === "full" ? "[CAVEMAN]" : `[CAVEMAN:${mode.toUpperCase()}]`
  } catch {
    return ""
  }
}

function formatCost(value: unknown): string {
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) return ""
  const amount = value < 0.01 ? value.toFixed(4) : value.toFixed(2)
  return `$${amount.replace(/0+$/, "").replace(/\.$/, "")}`
}

export default Plugin.define({
  id: "ai-standards.statusline",
  setup(context) {
    const location = context.location ?? context.data.location.default()
    if (location) void context.data.location.vcs.sync(location).catch(() => {})

    return context.ui.slot({
      append: "prompt.footer.status",
      render: ({ sessionID }) => {
        const parts: string[] = []
        const directory = location?.directory
        if (directory) parts.push(context.ui.format.path(directory))

        const branch = location
          ? context.data.location.vcs.info(location)?.branch.current
          : undefined
        if (branch) parts.push(`⎇ ${branch}`)

        const model = context.ui.model.current()?.id
        if (model) parts.push(`🤖 ${model}`)

        if (sessionID) {
          const cost = formatCost(context.data.session.cost(sessionID))
          if (cost) parts.push(`💵 ${cost}`)
        }

        const ttl = cacheTTL()
        if (ttl) parts.push(`cache ${ttl}`)

        const badge = cavemanBadge()
        if (badge) parts.push(`🪨 ${badge}`)

        return parts.length ? <text>{parts.join("  |  ")}</text> : null
      },
    })
  },
})
