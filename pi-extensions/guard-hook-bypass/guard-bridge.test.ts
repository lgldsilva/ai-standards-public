import { test } from "node:test"
import assert from "node:assert/strict"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"
import {
  fromOpencode,
  fromPi,
  guardScriptPath,
  mightNeedGuard,
  runGuard,
} from "./guard-bridge.ts"

const GUARD = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "agent-hooks", "guard-hook-bypass.py")
const ENV_ON = "AI_STANDARDS_ALLOW_SKIP=1"

test("fromPi maps bash/write/edit to the Claude payload shape", () => {
  assert.deepEqual(fromPi("bash", { command: "ls" }), { tool_name: "Bash", tool_input: { command: "ls" } })
  assert.deepEqual(fromPi("write", { path: "/h/standards.env", content: ENV_ON }), {
    tool_name: "Write",
    tool_input: { file_path: "/h/standards.env", content: ENV_ON },
  })
  assert.deepEqual(fromPi("edit", { path: "/h/standards.env", edits: [{ oldText: "a", newText: ENV_ON }] }), {
    tool_name: "MultiEdit",
    tool_input: { file_path: "/h/standards.env", edits: [{ new_string: ENV_ON }] },
  })
  // Legacy single-edit shape and edits sent as a JSON string (some models do this).
  assert.deepEqual(fromPi("edit", { path: "p", oldText: "a", newText: "b" })?.tool_input.edits, [{ new_string: "b" }])
  assert.deepEqual(
    fromPi("edit", { path: "p", edits: JSON.stringify([{ oldText: "a", newText: "c" }]) })?.tool_input.edits,
    [{ new_string: "c" }],
  )
  assert.equal(fromPi("read", { path: "x" }), null)
})

test("fromOpencode maps bash/edit/write/multiedit/apply_patch", () => {
  assert.deepEqual(fromOpencode("bash", { command: "ls" }), { tool_name: "Bash", tool_input: { command: "ls" } })
  assert.deepEqual(fromOpencode("edit", { filePath: "/h/standards.env", oldString: "a", newString: ENV_ON }), {
    tool_name: "Edit",
    tool_input: { file_path: "/h/standards.env", new_string: ENV_ON },
  })
  assert.deepEqual(fromOpencode("write", { filePath: "f", content: "x" }), {
    tool_name: "Write",
    tool_input: { file_path: "f", content: "x" },
  })
  assert.deepEqual(fromOpencode("multiedit", { filePath: "f", edits: [{ newString: "y" }] })?.tool_input.edits, [
    { new_string: "y" },
  ])
  assert.deepEqual(fromOpencode("apply_patch", { patchText: "*** Begin Patch" }), {
    tool_name: "apply_patch",
    tool_input: { command: "*** Begin Patch" },
  })
  assert.equal(fromOpencode("read", { filePath: "x" }), null)
})

// Regression: OpenCode 2.x names the shell tool "shell" (not "bash"), so the
// guard never saw `git commit --no-verify` and the commit went through.
test("fromOpencode understands the OpenCode 2.x tool names", () => {
  assert.deepEqual(fromOpencode("shell", { command: "git commit --no-verify" }), {
    tool_name: "Bash",
    tool_input: { command: "git commit --no-verify" },
  })
  assert.equal(fromOpencode("edit", { path: "/h/standards.env", newString: "x" })?.tool_input.file_path, "/h/standards.env")
  assert.equal(fromOpencode("patch", { patchText: "p" })?.tool_input.command, "p")
})

test("mightNeedGuard skips the python spawn for ordinary calls only", () => {
  const yes = [
    "git commit --no-verify -m x",
    "git commit -n -m x",
    "AI_STANDARDS_SKIP=1 git push",
    "git -c core.HOOKSPATH=/dev/null status",
  ]
  for (const command of yes) assert.ok(mightNeedGuard({ tool_name: "Bash", tool_input: { command } }), command)
  assert.ok(!mightNeedGuard({ tool_name: "Bash", tool_input: { command: "ls -la" } }))
  assert.ok(mightNeedGuard({ tool_name: "Write", tool_input: { file_path: "/x/standards.env", content: "" } }))
  assert.ok(!mightNeedGuard({ tool_name: "Write", tool_input: { file_path: "/x/notes.md", content: ENV_ON } }))
  assert.ok(mightNeedGuard({ tool_name: "apply_patch", tool_input: { command: "*** Update File: a/standards.env" } }))
})

test("guardScriptPath honours AIS_HOME", () => {
  assert.equal(guardScriptPath({ AIS_HOME: "/src" }), "/src/agent-hooks/guard-hook-bypass.py")
  assert.match(guardScriptPath({ HOME: "/h" }), /\.config\/ai-standards\/agent-hooks\/guard-hook-bypass\.py$/)
})

// Regression: pi and OpenCode ran `git commit --no-verify` silently (no guard).
test("runGuard returns the guard's reason for a bypass, null otherwise", async () => {
  const bypass = await runGuard(fromPi("bash", { command: "git commit --no-verify -m x" })!, GUARD)
  assert.match(bypass ?? "", /--no-verify/)
  const denied = await runGuard(fromOpencode("bash", { command: "git push --no-verify" })!, GUARD, { deny: true })
  assert.match(denied ?? "", /blocked in this harness/)
  assert.equal(await runGuard(fromPi("bash", { command: "git commit -m ok" })!, GUARD), null)
  const env = await runGuard(fromPi("edit", { path: "/h/standards.env", edits: [{ oldText: "0", newText: ENV_ON }] })!, GUARD)
  assert.match(env ?? "", /ALLOW_SKIP/)
})

test("runGuard fails open when the guard is missing", async () => {
  assert.equal(await runGuard(fromPi("bash", { command: "git commit --no-verify" })!, "/nonexistent/guard.py"), null)
})
