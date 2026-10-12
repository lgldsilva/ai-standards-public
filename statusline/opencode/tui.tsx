/** @jsxImportSource @opentui/solid */

import { Plugin } from "@opencode/plugin/tui"
import { createSignal } from "solid-js"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { type Tone, usageParts } from "./usage-format.ts"
import { baseRates, formatModelPrice } from "./price-format.ts"
import { cavemanLabel, footerSegments, placeFooter } from "./footer-format.ts"
import { createUsageSource } from "./usage-source.ts"
import { createCatalogSource } from "./catalog-source.ts"
import { formatUsd, messageCost, type Rates } from "./catalog-price.ts"
import { formatCacheLabel, idleCompactConfig, providerDeadline, shouldIdleCompact } from "../cache-policy.ts"

function cavemanMode(): string {
  const home = process.env.HOME
  if (!home) return ""
  try {
    return cavemanLabel(readFileSync(join(home, ".config/opencode/.caveman-active"), "utf8"))
  } catch {
    return ""
  }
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

    const [tick, setTick] = createSignal(0)
    // Width of the host's footer row; nothing is drawn before the first measurement.
    const [rowWidth, setRowWidth] = createSignal(0)
    let row: any
    let self: any
    const ROW_GAP = 2 // the host's footer row uses gap 2
    const onRowResize = () => setRowWidth(row?.width ?? 0)
    // The footer row (directory:branch, this segment, shortcuts) is a single flex row. Letting it
    // wrap moves this segment to its own line when a long path or branch leaves no room, instead
    // of squeezing both. rowGap 0: the row's gap of 2 would otherwise add blank lines.
    function adoptRow(el: any) {
      self = el
      const parent = el?.parent
      if (!parent || parent === row) return
      row?.off?.("resize", onRowResize)
      row = parent
      row.flexWrap = "wrap"
      row.rowGap = 0
      row.on?.("resize", onRowResize)
      onRowResize()
    }
    const usage = createUsageSource(() => setTick((n) => n + 1))
    const catalog = createCatalogSource()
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

    // Price of the selected model (USD per 1M tokens) from the host catalog, the same list the
    // built-in footer reads. Subscription providers (e.g. `openai` via ChatGPT/Codex login) are
    // listed without cost; then the public models.dev API price is shown, marked as estimated.
    // Never throws: a missing API just hides the segment.
    function priceOf(sessionID: string | undefined, current: any): { text: string; estimated: boolean } {
      try {
        const providerID = providerOf(sessionID, current)
        const modelID = modelOf(current)
        if (!providerID || !modelID) return { text: "", estimated: false }
        const models = (context.data as any).location.model.list(location)
        const record = Array.isArray(models)
          ? models.find((m: any) => m?.providerID === providerID && m?.id === modelID)
          : undefined
        const listed = formatModelPrice(baseRates(record?.cost))
        if (listed) return { text: listed, estimated: false }
        const rates = catalog.rates(providerID, modelID)
        return { text: rates ? formatModelPrice(rates) : "", estimated: Boolean(rates) }
      } catch {
        return { text: "", estimated: false }
      }
    }

    // API-equivalent cost of the session when the host bills nothing per token (its own footer
    // shows real spend, so this stays empty once the session cost is above zero).
    function estimatedCost(sessionID: string | undefined, current: any): string {
      if (!sessionID) return ""
      try {
        if ((context.data.session.cost(sessionID) ?? 0) > 0) return ""
        const messages: any[] = (context.data.session as any).message?.list?.(sessionID) ?? []
        const fallback: [string, string] = [providerOf(sessionID, current), modelOf(current)]
        let total = 0
        for (const m of messages) {
          if (m?.type !== "assistant" || !m.tokens) continue
          const provider = m.model?.providerID ?? m.providerID ?? fallback[0]
          const model = m.model?.id ?? m.model?.modelID ?? m.modelID ?? fallback[1]
          const rates: Rates | undefined = catalog.rates(provider, model)
          if (rates) total += messageCost(m.tokens, rates)
        }
        return formatUsd(total)
      } catch {
        return ""
      }
    }

    // Theme colours for the shell renderer's roles (pace green/amber/red, mint balance, amber caveman).
    function toneColor(tone: Tone | undefined) {
      const t = context.theme.text as any
      switch (tone) {
        case "muted":
          return t.muted
        case "good":
        case "money":
          return t.feedback?.success?.base ?? t.base
        case "warn":
        case "caveman":
          return t.feedback?.warning?.base ?? t.base
        case "bad":
          return t.feedback?.error?.base ?? t.base
        default:
          return t.base
      }
    }

    // The host's own footer label, `~/dir:branch`, at its natural (untruncated) width.
    function locationLabel(sessionID: string | undefined): string {
      try {
        const loc = (sessionID && (context.data.session as any).get?.(sessionID)?.location) || location
        if (!loc?.directory) return ""
        const dir = context.ui.format.path(loc.directory)
        const branch = context.data.location.vcs.info(loc)?.branch.current
        return branch ? `${dir}:${branch}` : dir
      } catch {
        return ""
      }
    }

    // Columns taken by the row's items after this segment (shortcuts, subagent count).
    function trailingWidth(): number {
      const kids: any[] = row?.getChildren?.() ?? []
      const after = kids.slice(kids.indexOf(self) + 1).filter((k) => (k?.width ?? 0) > 0)
      if (!self || kids.indexOf(self) < 0 || !after.length) return 0
      return after.reduce((n, k) => n + k.width, 0) + ROW_GAP * (after.length - 1)
    }

    const slot = context.ui.slot({
      append: "prompt.footer.status",
      render: ({ sessionID }) => {
        activeSession = sessionID
        tick() // re-render every second and when async usage data arrives
        const current = context.ui.model.current() as any
        const model = modelOf(current)
        usage.setProvider(providerOf(sessionID, current))
        const now = Math.floor(Date.now() / 1000)
        const price = model ? priceOf(sessionID, current) : { text: "", estimated: false }
        const segments = footerSegments({
          cache: sessionID ? formatCacheLabel(Date.now(), deadlineFor(sessionID).deadline) : "",
          usage: usageParts(usage.current(), now),
          usageCompact: usageParts(usage.current(), now, undefined, false),
          price: price.text,
          priceEstimated: price.estimated,
          cost: price.estimated ? estimatedCost(sessionID, current) : "",
          caveman: cavemanMode(),
        })
        if (!segments.length) return null
        // Inline after directory:branch when everything fits; otherwise as wide as the row minus
        // the shortcuts, so the wrapping row puts it on the next line beside them.
        const place = placeFooter(segments, {
          width: rowWidth(),
          location: locationLabel(sessionID).length,
          trailing: trailingWidth(),
          gap: ROW_GAP,
        })
        return (
          <box
            ref={(el: any) => queueMicrotask(() => adoptRow(el))}
            flexGrow={0}
            flexShrink={0}
            width={place.width}
          >
            <text wrapMode="none">
              {place.parts.map((p) => (
                <span style={{ fg: toneColor(p.tone) }}>{p.text}</span>
              ))}
            </text>
          </box>
        )
      },
    })
    return () => {
      row?.off?.("resize", onRowResize)
      clearInterval(clock)
      usage.dispose()
      slot()
    }
  },
})
