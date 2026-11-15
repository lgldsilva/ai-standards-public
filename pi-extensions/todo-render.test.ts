import test from "node:test";
import assert from "node:assert/strict";
import {
	composeTodoText,
	renderTodoResult,
	type Todo,
	type TodoDetails,
	type TodoTone,
} from "./todo-render.ts";

const colorize = (tone: TodoTone, text: string) => `<${tone}>${text}</${tone}>`;

const todo = (id: number, text: string, done = false): Todo => ({ id, text, done });

const details = (over: Partial<TodoDetails> = {}): TodoDetails => ({
	action: "list",
	todos: [],
	nextId: 1,
	...over,
});

// Regression: pi records `details: {}` when the tool call fails schema
// validation. renderResult used to fall through its switch with no default
// and return undefined, crashing the TUI (earendil-works/pi#11818).
test("schema-validation failure (details {}) falls back instead of leaking undefined", () => {
	const segments = renderTodoResult({} as TodoDetails, "Invalid parameters", false);
	assert.equal(segments, undefined);
	assert.equal(composeTodoText(segments, "Invalid parameters", colorize), "Invalid parameters");
});

test("missing details falls back to raw content text", () => {
	assert.equal(renderTodoResult(undefined, "raw output", true), undefined);
	assert.equal(composeTodoText(undefined, "raw output", colorize), "raw output");
});

test("details with a non-string action falls back", () => {
	assert.equal(renderTodoResult({ action: 42 as unknown as TodoDetails["action"] } as TodoDetails, "x", true), undefined);
});

test("error details render as an error-toned line", () => {
	assert.deepEqual(renderTodoResult(details({ error: "text required" }), "", false), [
		{ text: "Error: text required", tone: "error" },
	]);
});

test("empty list renders dim placeholder", () => {
	assert.deepEqual(renderTodoResult(details(), "", false), [{ text: "No todos", tone: "dim" }]);
});

test("collapsed list shows at most five items plus a truncation hint", () => {
	const todos = Array.from({ length: 7 }, (_, i) => todo(i + 1, `task ${i + 1}`, i % 2 === 0));
	const segments = renderTodoResult(details({ todos }), "", false);
	assert.ok(segments);
	assert.deepEqual(segments[0], { text: "7 todo(s):", tone: "muted" });
	assert.ok(segments.some((s) => s.text === "\n... 2 more" && s.tone === "dim"));
	const text = composeTodoText(segments, "", colorize);
	assert.ok(text.includes("task 5"));
	assert.ok(!text.includes("task 6"));
	assert.ok(text.includes("✓"));
	assert.ok(text.includes("○"));
});

test("expanded list shows every item", () => {
	const todos = Array.from({ length: 7 }, (_, i) => todo(i + 1, `task ${i + 1}`));
	const segments = renderTodoResult(details({ todos }), "", true);
	assert.ok(segments);
	const text = composeTodoText(segments, "", colorize);
	assert.ok(text.includes("task 7"));
	assert.ok(!text.includes("... 2 more"));
});

test("add renders the newest todo with success/accent/muted tones", () => {
	const segments = renderTodoResult(details({ action: "add", todos: [todo(1, "first"), todo(2, "second")] }), "", false);
	assert.deepEqual(segments, [
		{ text: "✓ Added ", tone: "success" },
		{ text: "#2", tone: "accent" },
		{ text: " ", tone: "text" },
		{ text: "second", tone: "muted" },
	]);
	assert.equal(composeTodoText(segments, "", colorize), "<success>✓ Added </success><accent>#2</accent> <muted>second</muted>");
});

test("add without todos falls back instead of throwing on the newest item", () => {
	const segments = renderTodoResult(details({ action: "add", todos: [] }), "Added todo #3: x", false);
	assert.deepEqual(segments, [{ text: "Added todo #3: x", tone: "muted" }]);
});

test("toggle and clear keep their success+muted shape", () => {
	assert.deepEqual(renderTodoResult(details({ action: "toggle" }), "Todo #1 completed", false), [
		{ text: "✓ ", tone: "success" },
		{ text: "Todo #1 completed", tone: "muted" },
	]);
	assert.deepEqual(renderTodoResult(details({ action: "clear" }), "", false), [
		{ text: "✓ ", tone: "success" },
		{ text: "Cleared all todos", tone: "muted" },
	]);
});

test("unknown action renders the raw content text uncolored", () => {
	const segments = renderTodoResult(
		details({ action: "unknown" as TodoDetails["action"] }),
		"Unknown action: unknown",
		false,
	);
	assert.deepEqual(segments, [{ text: "Unknown action: unknown", tone: "text" }]);
	assert.equal(composeTodoText(segments, "", colorize), "Unknown action: unknown");
});
