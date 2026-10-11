/** @jsxImportSource @opentui/solid */

import { Plugin } from "@opencode/plugin/tui"
import { createSignal } from "solid-js"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { formatUsage } from "./usage-format.ts"
import { baseRates, formatModelPrice } from "./price-format.ts"
import { createUsageSource } from "./usage-source.ts"
import { formatCacheLabel, providerDeadline } from "../cache-policy.ts"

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

// ui.model.current() is {providerID, modelID, variant} in v2; older hosts exposed `id`.
function modelOf(current: any): string {
  const id = current?.modelID ?? current?.id
  return typeof id === "string" ? id : ""
}

export default Plugin.define({
  id: "ai-standards.statusline",
  setup(context) {
    const location = context.location ?? context.data.location.default()
    if (location) void context.data.location.vcs.sync(location).catch(() => {})

    const [tick, setTick] = createSignal(0)
    const usage = createUsageSource(() => setTick((n) => n + 1))
    // No idle compaction here: OpenCode summarizes a text rendering of the transcript,
    // which never matches the cached prefix, so compacting early saves nothing.

    function epochMs(value: unknown): number {
      if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) return 0
      return value > 1e12 ? value : value * 1000
    }

    // The cache lifetime restarts when a request starts, so anchor on time.created.
    function cacheAnchor(id: string): number {
      let anchor = 0
      let messages: any[] = []
      try {
        messages = (context.data.session as any).message?.list?.(id) ?? []
      } catch {
        messages = []
      }
      for (const message of messages) {
        if (message?.type === "assistant") anchor = Math.max(anchor, epochMs(message.time?.created ?? message.time?.completed))
      }
      return anchor
    }

    function deadlineFor(id: string) {
      const current = context.ui.model.current() as any
      return providerDeadline({
        provider: providerOf(id, current),
        modelID: modelOf(current),
        anchorMs: cacheAnchor(id),
        env: process.env,
      })
    }

    const clock = setInterval(() => setTick((n) => n + 1), 1000)
    clock.unref?.()

    function providerOf(sessionID: string | undefined, current: any): string {
      if (typeof current?.providerID === "string" && current.providerID) return current.providerID
      try {
        const p = (context.data.session as any).get?.(sessionID)?.model?.providerID
        if (typeof p === "string" && p) return p
      } catch {}
      const id = modelOf(current)
      return id.includes("/") ? id.split("/")[0] : ""
    }

    // Price of the selected model from the host catalog (USD per 1M tokens), the same
    // list the built-in footer reads. Never throws: a missing API just hides the segment.
    function priceOf(sessionID: string | undefined, current: any): string {
      try {
        const providerID = providerOf(sessionID, current)
        const modelID = modelOf(current)
        if (!providerID || !modelID) return ""
        const models = (context.data as any).location.model.list(location)
        const record = Array.isArray(models)
          ? models.find((m: any) => m?.providerID === providerID && m?.id === modelID)
          : undefined
        return formatModelPrice(baseRates(record?.cost))
      } catch {
        return ""
      }
    }

    const slot = context.ui.slot({
      append: "prompt.footer.status",
      render: ({ sessionID }) => {
        const parts: string[] = []
        const directory = location?.directory
        if (directory) parts.push(context.ui.format.path(directory))

        const branch = location
          ? context.data.location.vcs.info(location)?.branch.current
          : undefined
        if (branch) parts.push(`⎇ ${branch}`)

        const current = context.ui.model.current() as any
        const model = modelOf(current)
        if (model) parts.push(`🤖 ${model}`)
        const price = model ? priceOf(sessionID, current) : ""
        if (price) parts.push(price)

        if (sessionID) {
          const cost = formatCost(context.data.session.cost(sessionID))
          if (cost) parts.push(`💵 ${cost}`)
        }

        if (sessionID) {
          const label = formatCacheLabel(Date.now(), deadlineFor(sessionID))
          if (label) parts.push(label)
        }

        tick() // re-render when async usage data arrives
        usage.setProvider(providerOf(sessionID, current))
        parts.push(...formatUsage(usage.current(), Math.floor(Date.now() / 1000)))

        const badge = cavemanBadge()
        if (badge) parts.push(`🪨 ${badge}`)

        return parts.length ? <text>{parts.join("  |  ")}</text> : null
      },
    })
    return () => {
      clearInterval(clock)
      usage.dispose()
      slot()
    }
  },
})
