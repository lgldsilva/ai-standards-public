// Pure helpers for the footer's script run: the width handed to statusline-command.sh
// and the lines kept from its output.

/** Columns kept free for the "  cache 59m59" suffix render() appends to the last line. */
export const CACHE_LABEL_RESERVE = 14;
/** The script prints one line, or two (where / metrics) when one does not fit. */
export const MAX_SCRIPT_LINES = 2;

/** Script lines to show: the first MAX_SCRIPT_LINES non-empty ones, or null when there are none. */
export function scriptLines(out: string | null): string | null {
	const lines = (out ?? "")
		.split("\n")
		.map((l) => l.trimEnd())
		.filter((l) => l.length > 0)
		.slice(0, MAX_SCRIPT_LINES);
	return lines.length > 0 ? lines.join("\n") : null;
}

/** AI_STATUSLINE_COLUMNS for a footer `width`: "0" (unknown) until pi has rendered once. */
export function scriptColumns(width: number): string {
	return String(width > 0 ? Math.max(1, width - CACHE_LABEL_RESERVE) : 0);
}

