/**
 * Pure rendering logic for the todo extension's renderResult.
 *
 * pi crashes on purpose when a tool renderer returns `undefined`
 * (renderCall/renderResult must always return a Component; see
 * earendil-works/pi issue #11818). A schema-validation failure records the
 * tool result as `details: {}`, which used to fall through the extension's
 * `switch` without a default branch and leak `undefined` into MouseRegion.
 * Keeping the decision here makes it coverable by `node --test` without
 * importing pi-tui.
 */

export interface Todo {
	id: number;
	text: string;
	done: boolean;
}

export interface TodoDetails {
	action: "list" | "add" | "toggle" | "clear";
	todos: Todo[];
	nextId: number;
	error?: string;
}

export type TodoTone = "text" | "dim" | "muted" | "accent" | "success" | "error";

export interface TodoSegment {
	text: string;
	tone: TodoTone;
}

const seg = (text: string, tone: TodoTone): TodoSegment => ({ text, tone });

/**
 * Decide what renderResult shows for a todo tool result.
 *
 * Returns `undefined` only when the result carries no usable details (e.g.
 * `{}` recorded after a schema-validation failure); the caller must then fall
 * back to the raw content text. It must never propagate `undefined` to pi.
 */
export function renderTodoResult(
	details: TodoDetails | undefined,
	contentText: string,
	expanded: boolean,
): TodoSegment[] | undefined {
	if (!details || typeof details.action !== "string") return undefined;
	if (details.error) return [seg(`Error: ${details.error}`, "error")];

	const todos = Array.isArray(details.todos) ? details.todos : [];

	switch (details.action) {
		case "list": {
			if (todos.length === 0) return [seg("No todos", "dim")];
			const segments: TodoSegment[] = [seg(`${todos.length} todo(s):`, "muted")];
			const display = expanded ? todos : todos.slice(0, 5);
			for (const t of display) {
				segments.push(seg(`\n${t.done ? "✓" : "○"} `, t.done ? "success" : "dim"));
				segments.push(seg(`#${t.id} `, "accent"));
				segments.push(seg(t.text, t.done ? "dim" : "muted"));
			}
			if (!expanded && todos.length > 5) {
				segments.push(seg(`\n... ${todos.length - 5} more`, "dim"));
			}
			return segments;
		}

		case "add": {
			const added = todos[todos.length - 1];
			if (!added) return [seg(contentText, "muted")];
			return [
				seg("✓ Added ", "success"),
				seg(`#${added.id}`, "accent"),
				seg(" ", "text"),
				seg(added.text, "muted"),
			];
		}

		case "toggle":
			return [seg("✓ ", "success"), seg(contentText, "muted")];

		case "clear":
			return [seg("✓ ", "success"), seg("Cleared all todos", "muted")];

		default:
			return [seg(contentText, "text")];
	}
}

/**
 * Compose segments into the final string. Missing segments fall back to
 * `fallbackText` so the caller can always hand pi a component. Tones map to
 * `colorize`; the `"text"` tone stays uncolored.
 */
export function composeTodoText(
	segments: TodoSegment[] | undefined,
	fallbackText: string,
	colorize: (tone: TodoTone, text: string) => string,
): string {
	if (!segments) return fallbackText;
	return segments.map((s) => (s.tone === "text" ? s.text : colorize(s.tone, s.text))).join("");
}
