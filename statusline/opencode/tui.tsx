/** @jsxImportSource @opentui/solid */

import { Plugin } from "@opencode/plugin/tui"
import { createSignal } from "solid-js"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { formatUsage } from "./usage-format.ts"
import { baseRates, formatModelPrice } from "./price-format.ts"
import { createUsageSource } from "./usage-source.ts"
import { formatCacheLabel, idleCompactConfig, providerDeadline, shouldIdleCompact } from "../cache-policy.ts"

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
    let activeSession: string | undefined
    let firedForExpiry = 0

    function epochMs(value: unknown): number {
      if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) return 0
      return value > 1e12 ? value : value * 1000
    }

    function sessionSnapshot(id: string): { anchor: number; userAt: number; tokens: number | null } {
      let anchor = 0
      let userAt = 0
      let tokens: number | null = null
      let messages: any[] = []
      try {
        messages = (context.data.session as any).message?.list?.(id) ?? []
      } catch {
        messages = []
      }
      for (const message of messages) {
        if (message?.type === "assistant") {
          const at = epochMs(message.time?.completed ?? message.time?.created)
          if (at >= anchor) {
            anchor = at
            const usageTokens = message.tokens
            tokens = usageTokens
              ? (usageTokens.input ?? 0) + (usageTokens.cache?.read ?? 0) + (usageTokens.cache?.write ?? 0)
              : null
          }
        } else if (message?.type === "user") {
          userAt = Math.max(userAt, epochMs(message.time?.created))
        }
      }
      return { anchor, userAt, tokens }
    }

    function deadlineFor(id: string) {
      const snap = sessionSnapshot(id)
      const current = context.ui.model.current() as any
      return {
        snap,
        deadline: providerDeadline({
          provider: providerOf(id, current),
          modelID: modelOf(current),
          anchorMs: snap.anchor,
          env: process.env,
        }),
      }
    }

    async function maybeCompact() {
      const id = activeSession
      if (!id) return
      const cfg = idleCompactConfig(process.env)
      if (!cfg.enabled) return
      let status = "running"
      let pending = 0
      try {
        status = context.data.session.status(id)
        pending = (context.data.session as any).pending?.list?.(id)?.length ?? 0
      } catch {
        return
      }
      const { snap, deadline } = deadlineFor(id)
      const activity = Math.max(snap.anchor, snap.userAt)
      const idle = status === "idle" && pending === 0
      if (
        !shouldIdleCompact({
          enabled: true,
          now: Date.now(),
          idleSince: idle && activity > 0 ? activity : null,
          idleAfterMs: cfg.idleAfterMs,
          deadline,
          marginMs: cfg.marginMs,
          contextTokens: snap.tokens,
          minTokens: cfg.minTokens,
          inFlight: !idle,
          composerDirty: false,
          alreadyFiredForWindow: deadline != null && firedForExpiry === deadline.expiresAt,
        })
      ) {
        return
      }
      firedForExpiry = deadline!.expiresAt
      try {
        await (context.client as any).session.compact({ sessionID: id })
      } catch {
        // Keep firedForExpiry so a failed compact is not retried every second.
      }
    }

    const clock = setInterval(() => {
      setTick((n) => n + 1)
      void maybeCompact()
    }, 1000)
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
        activeSession = sessionID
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
          const { deadline } = deadlineFor(sessionID)
          const label = formatCacheLabel(Date.now(), deadline)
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
