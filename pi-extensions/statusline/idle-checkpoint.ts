/** Pure pieces of the idle checkpoint: the prompt, the compaction pointer, and reading the answer. */
import type { AssistantMessage } from "@earendil-works/pi-ai";

export const REQUEST_TYPE = "ai-standards-idle-compact";
export const SUMMARY_PROMPT = [
	"The user stepped away. Write a checkpoint that will replace this whole conversation in your context when they return.",
	"Do not call tools. Answer with the checkpoint only, as markdown with these sections:",
	"## Goal (the user's request and constraints)",
	"## Decisions (what was decided and why)",
	"## Files (paths read or changed, and their current state)",
	"## Commands and results (what ran and what it showed)",
	"## Open problems",
	"## Next steps (exactly what to do next)",
	"Keep every detail needed to continue the work; drop chatter.",
].join("\n");

export const COMPACTION_POINTER =
	"Idle checkpoint. The assistant message that follows summarizes the whole conversation before it; it was written while the prompt cache was warm.";

export interface BranchEntry {
	id: string;
	type: string;
	message?: { role?: string };
}

export interface Checkpoint {
	entryId: string;
	text: string;
}

/** The finished answer of the summary turn, or null when it did not end cleanly with text. */
export function checkpointFrom(entries: readonly BranchEntry[]): Checkpoint | null {
	for (let i = entries.length - 1; i >= 0; i--) {
		const entry = entries[i];
		if (entry.type !== "message" || entry.message?.role !== "assistant") continue;
		const message = entry.message as AssistantMessage;
		if (message.stopReason !== "stop") return null;
		if (message.content.some((part) => part.type === "toolCall")) return null;
		const text = message.content
			.filter((part): part is { type: "text"; text: string } => part.type === "text")
			.map((part) => part.text)
			.join("\n")
			.trim();
		return text ? { entryId: entry.id, text } : null;
	}
	return null;
}
