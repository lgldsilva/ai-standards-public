// Async, render-independent fetcher for ai-usage. Never call from render; read `current()` instead.
import { execFile } from "node:child_process"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import type { UsageCache } from "./usage-format.ts"

const TIMEOUT_MS = 2000
const REFRESH_MS = 60_000

function readJson(path: string): any {
  try {
    return JSON.parse(readFileSync(path, "utf8"))
  } catch {
    return undefined
  }
}

/** Reads only `.[providerID].type`; maps OpenCode "api" -> "api_key". */
export function authType(providerID: string, home = process.env.HOME ?? ""): string {
  const t = readJson(join(home, ".local/share/opencode/auth.json"))?.[providerID]?.type
  return t === "oauth" ? "oauth" : t ? "api_key" : ""
}

export function baseURL(providerID: string, home = process.env.HOME ?? ""): string {
  const v = readJson(join(home, ".config/opencode/opencode.json"))?.provider?.[providerID]?.options?.baseURL
  return typeof v === "string" ? v : ""
}

function run(bin: string, args: string[], input: string | undefined, env: NodeJS.ProcessEnv): Promise<string> {
  return new Promise((resolve) => {
    try {
      const child = execFile(bin, args, { timeout: TIMEOUT_MS, env, maxBuffer: 1 << 20 }, (err, stdout) =>
        resolve(err ? "" : String(stdout)),
      )
      child.stdin?.on("error", () => {})
      child.stdin?.end(input ?? "")
    } catch {
      resolve("")
    }
  })
}

export function createUsageSource(onUpdate: () => void) {
  const home = process.env.HOME ?? ""
  const bin = join(process.env.AI_STANDARDS_HOME ?? join(home, ".config/ai-standards"), "statusline/usage/ai-usage")
  let provider = ""
  let cache: UsageCache | null = null
  let timer: ReturnType<typeof setInterval> | undefined
  let retryTimer: ReturnType<typeof setTimeout> | undefined
  let seq = 0
  let retried = false
  let disposed = false

  async function refresh() {
    if (disposed || !provider) return
    const mine = ++seq
    const p = provider
    const payload = {
      harness: "opencode",
      model: { provider: p, base_url: baseURL(p, home) },
      auth: authType(p, home),
    }
    const env = { ...process.env, AI_USAGE_HARNESS: "opencode" }
    const id = (await run(bin, ["resolve"], JSON.stringify(payload), env)).trim()
    let next: UsageCache | null = null
    if (/^[a-z0-9_-]+$/.test(id)) {
      try {
        next = JSON.parse(await run(bin, ["get", id, "--json"], undefined, env))
      } catch {}
    }
    if (disposed || mine !== seq || p !== provider) return
    cache = next
    onUpdate()
    // A cold cache only kicks off ai-usage's background refresh; look again shortly.
    if (!next && !retried) {
      retried = true
      retryTimer = setTimeout(() => {
        retryTimer = undefined
        void refresh()
      }, 5000)
      retryTimer.unref?.()
    }
  }

  return {
    current: () => cache,
    /** Call from render with the current providerID; triggers async refresh only on change. */
    setProvider(next: string) {
      if (disposed || next === provider) return
      provider = next
      cache = null
      retried = false
      if (retryTimer) clearTimeout(retryTimer)
      retryTimer = undefined
      void refresh()
      if (!timer && next) {
        timer = setInterval(() => void refresh(), REFRESH_MS)
        timer.unref?.()
      }
    },
    dispose() {
      disposed = true
      if (timer) clearInterval(timer)
      if (retryTimer) clearTimeout(retryTimer)
      timer = undefined
      retryTimer = undefined
      seq++
    },
  }
}
