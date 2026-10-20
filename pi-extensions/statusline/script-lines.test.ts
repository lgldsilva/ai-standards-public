import test from "node:test";
import assert from "node:assert/strict";
import { CACHE_LABEL_RESERVE, scriptColumns, scriptLines } from "./script-lines.ts";

test("scriptLines keeps up to two non-empty lines", () => {
	assert.equal(scriptLines(" ~ main  | Opus\n"), " ~ main  | Opus");
	assert.equal(scriptLines(" ~ main\n 29% $1.82\n"), " ~ main\n 29% $1.82");
	assert.equal(scriptLines("a\n\nb\nc\n"), "a\nb");
	assert.equal(scriptLines("a   \n"), "a");
});

test("scriptLines: empty or failed output is null", () => {
	assert.equal(scriptLines(null), null);
	assert.equal(scriptLines(""), null);
	assert.equal(scriptLines("\n  \n"), null);
});

test("scriptColumns reserves room for the cache label, 0 when unknown", () => {
	assert.equal(scriptColumns(0), "0");
	assert.equal(scriptColumns(-3), "0");
	assert.equal(scriptColumns(120), String(120 - CACHE_LABEL_RESERVE));
	assert.equal(scriptColumns(5), "1");
});
