// Pure assembly of the plugin's footer segment. OpenCode already shows the model in the prompt
// and directory:branch, context tokens and session cost in its footer; none is repeated here.
// Same emoji and colour roles as the shell renderer; glyphs that many fonts lack (🪨, ⎇, Nerd
// Font icons) are not used.

import { type Part, partsText } from "./usage-format.ts"

/** One footer segment; `compact` is a shorter fallback used before dropping segments. */
export type Segment = { parts: Part[]; compact?: Part[] }

export type FooterInput = {
  cache?: string
  /** usageParts() with and without reset times. */
  usage?: Part[][]
  usageCompact?: Part[][]
  /** Selected model's list price, `$0.30/$1.20` (USD per 1M input/output tokens). */
  price?: string
  /** True when the price is the public catalog's API price for a subscription model. */
  priceEstimated?: boolean
  /** API-equivalent session cost (`$0.42`) when the host bills nothing per token. */
  cost?: string
  caveman?: string
}

export const SEPARATOR = "  "

/** Terminal columns of `s`: emoji (astral plane, ⌚⌛, ⏩–⏳, ⏸–⏺) take two. */
export function displayWidth(s: string): number {
  let n = 0
  for (const ch of s) {
    const cp = ch.codePointAt(0) ?? 0
    const wide =
      cp >= 0x1f000 ||
      (cp >= 0x231a && cp <= 0x231b) ||
      (cp >= 0x23e9 && cp <= 0x23f3) ||
      (cp >= 0x23f8 && cp <= 0x23fa)
    n += wide ? 2 : 1
  }
  return n
}

/** Caveman badge as in the shell renderer: `🗿 [CAVEMAN]`, `🗿 [CAVEMAN:LITE]`; "" when off. */
export function cavemanLabel(raw: string | null | undefined): string {
  const mode = (raw ?? "")
    .slice(0, 64)
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9-]/g, "")
  if (!mode || mode === "off") return ""
  return mode === "full" ? "🗿 [CAVEMAN]" : `🗿 [CAVEMAN:${mode.toUpperCase()}]`
}

/** Segments in priority order (most important first); empty ones are left out. */
export function footerSegments(input: FooterInput): Segment[] {
  const usage = input.usage ?? []
  const compact = input.usageCompact ?? []
  const segments: Segment[] = [
    { parts: input.cache ? [{ text: input.cache, tone: "muted" }] : [] },
    ...usage.map((parts, i) => ({ parts, compact: compact[i] })),
    { parts: input.cost ? [{ text: `💵 ≈${input.cost}`, tone: "money" }] : [] },
    { parts: input.price ? [{ text: `🏷 ${input.priceEstimated ? "≈" : ""}${input.price}` }] : [] },
    { parts: input.caveman ? [{ text: input.caveman, tone: "caveman" }] : [] },
  ]
  return segments.filter((s) => s.parts.length > 0)
}

function join(segments: Part[][]): Part[] {
  return segments.flatMap((parts, i) => (i === 0 ? parts : [{ text: SEPARATOR }, ...parts]))
}

/** Columns of a line of parts. */
export const lineWidth = (parts: Part[]): number => displayWidth(partsText(parts))

/**
 * The richest line that fits `width` columns: every segment in full, then with compact
 * fallbacks, then dropping segments from the lowest priority. Empty when nothing fits.
 * A negative or non-finite width means "unknown" and returns the full line.
 */
export function fitFooter(segments: Segment[], width: number): Part[] {
  const full = join(segments.map((s) => s.parts))
  if (!Number.isFinite(width) || width < 0 || lineWidth(full) <= width) return full
  const short = segments.map((s) => s.compact || s.parts)
  for (let n = short.length; n > 0; n--) {
    const line = join(short.slice(0, n))
    if (lineWidth(line) <= width) return line
  }
  return []
}

export type Placement = { parts: Part[]; width: number }

/**
 * Where the segment goes in the host's wrapping footer row (`gap` columns between items).
 * Inline after directory:branch when every segment fits there (compact forms allowed);
 * otherwise a box as wide as the row, which always wraps onto its own line and leaves the
 * first line to directory:branch (narrower boxes could still squeeze it). A zero row width
 * (not measured yet) draws nothing.
 */
export function placeFooter(
  segments: Segment[],
  row: { width: number; location: number; trailing: number; gap: number },
): Placement {
  if (row.width <= 0 || !segments.length) return { parts: [], width: 0 }
  const full = join(segments.map((s) => s.parts))
  const compact = join(segments.map((s) => s.compact || s.parts))
  const inline = row.width - row.location - row.gap - (row.trailing > 0 ? row.trailing + row.gap : 0)
  if (lineWidth(full) <= inline) return { parts: full, width: lineWidth(full) }
  if (lineWidth(compact) <= inline) return { parts: compact, width: lineWidth(compact) }
  return { parts: fitFooter(segments, row.width), width: row.width }
}
