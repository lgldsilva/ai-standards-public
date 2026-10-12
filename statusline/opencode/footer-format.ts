// Pure assembly of the plugin's footer segment. OpenCode already shows the model in the prompt
// and directory:branch, context tokens and session cost in its footer; none is repeated here.
// Everything is ASCII apart from the host's own " · " separator: GNU screen 4.x and many
// terminal fonts mis-measure or cannot draw emoji, which garbles the whole row.

/** One footer segment; `compact` is a shorter fallback used before dropping segments. */
export type Segment = { text: string; compact?: string }

export type FooterInput = {
  cache?: string
  /** formatUsage() with and without reset times. */
  usage?: string[]
  usageCompact?: string[]
  /** Selected model's list price, `$0.30/$1.20` (USD per 1M input/output tokens). */
  price?: string
  caveman?: string
}

export const SEPARATOR = " · "

/** Caveman mode from ~/.config/opencode/.caveman-active: "caveman", "caveman:lite", or "" when off. */
export function cavemanLabel(raw: string | null | undefined): string {
  const mode = (raw ?? "")
    .slice(0, 64)
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9-]/g, "")
  if (!mode || mode === "off") return ""
  return mode === "full" ? "caveman" : `caveman:${mode}`
}

/** Segments in priority order (most important first); empty ones are left out. */
export function footerSegments(input: FooterInput): Segment[] {
  const usage = input.usage ?? []
  const compact = input.usageCompact ?? []
  const segments: Segment[] = [
    { text: input.cache ?? "" },
    ...usage.map((text, i) => ({ text, compact: compact[i] })),
    { text: input.price ? `${input.price}/M` : "" },
    { text: input.caveman ?? "" },
  ]
  return segments.filter((s) => s.text)
}

/**
 * The richest line that fits `width` columns: every segment in full, then with compact
 * fallbacks, then dropping segments from the lowest priority. "" when nothing fits.
 * A negative or non-finite width means "unknown" and returns the full line.
 */
export function fitFooter(segments: Segment[], width: number): string {
  const full = segments.map((s) => s.text).join(SEPARATOR)
  if (!Number.isFinite(width) || width < 0 || full.length <= width) return full
  const short = segments.map((s) => s.compact || s.text)
  for (let n = short.length; n > 0; n--) {
    const line = short.slice(0, n).join(SEPARATOR)
    if (line.length <= width) return line
  }
  return ""
}

export type Placement = { line: string; width: number }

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
  if (row.width <= 0 || !segments.length) return { line: "", width: 0 }
  const full = segments.map((s) => s.text).join(SEPARATOR)
  const compact = segments.map((s) => s.compact || s.text).join(SEPARATOR)
  const inline = row.width - row.location - row.gap - (row.trailing > 0 ? row.trailing + row.gap : 0)
  if (full.length <= inline) return { line: full, width: full.length }
  if (compact.length <= inline) return { line: compact, width: compact.length }
  return { line: fitFooter(segments, row.width), width: row.width }
}
