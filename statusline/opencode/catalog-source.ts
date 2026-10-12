// Reads OpenCode's cached models.dev catalog (~/.cache/opencode/models.json) for list prices of
// models the host reports without cost. Parsed once and re-read only when the file changes,
// checked at most once a minute. Never throws: a missing or broken file means "no estimate".

import { readFileSync, statSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"
import { catalogRates, type Rates } from "./catalog-price.ts"

const CHECK_MS = 60_000

export function createCatalogSource(env: NodeJS.ProcessEnv = process.env) {
  const file = join(env.XDG_CACHE_HOME || join(env.HOME || homedir(), ".cache"), "opencode", "models.json")
  let catalog: unknown = null
  let mtime = -1
  let checkedAt = 0
  const memo = new Map<string, Rates | undefined>()

  function refresh(now: number) {
    if (now - checkedAt < CHECK_MS) return
    checkedAt = now
    try {
      const m = statSync(file).mtimeMs
      if (m === mtime) return
      catalog = JSON.parse(readFileSync(file, "utf8"))
      mtime = m
      memo.clear()
    } catch {
      catalog = null
      mtime = -1
      memo.clear()
    }
  }

  return {
    rates(providerID: string, modelID: string, now = Date.now()): Rates | undefined {
      if (!providerID || !modelID) return undefined
      refresh(now)
      const key = `${providerID}\u0000${modelID}`
      if (!memo.has(key)) memo.set(key, catalogRates(catalog, providerID, modelID))
      return memo.get(key)
    },
  }
}
