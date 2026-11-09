// Bridges pi and OpenCode tool calls to agent-hooks/guard-hook-bypass.py, the
// single source of the bypass rules (core/30 §7). This file only translates each
// harness's tool shape into the Claude PreToolUse payload the guard reads; to
// change WHAT is blocked, edit the python guard, not this file.
//
// Lives here because pi-extensions/ must hold no symlinks; the OpenCode plugin
// (agent-hooks/opencode-guard/) reaches it through a same-directory symlink, so
// it must stay dependency-free.
import { spawn } from "node:child_process"
import { existsSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

export type GuardPayload = { tool_name: string; tool_input: Record<string, unknown> }
type Input = Record<string, unknown>

function editList(raw: unknown): unknown[] {
  if (typeof raw === "string") {
    try {
      const parsed = JSON.parse(raw)
      return Array.isArray(parsed) ? parsed : [parsed]
    } catch {
      return []
    }
  }
  if (Array.isArray(raw)) return raw
  return raw && typeof raw === "object" ? [raw] : []
}

function newStrings(edits: unknown[], key: string): { new_string: unknown }[] {
  return edits.map((e) => ({ new_string: (e as Input | null)?.[key] }))
}

/** pi tools: bash {command}, write {path, content}, edit {path, edits[{oldText,newText}]}. */
export function fromPi(tool: string, input: Input): GuardPayload | null {
  switch (tool) {
    case "bash":
      return { tool_name: "Bash", tool_input: { command: String(input.command ?? "") } }
    case "write":
      return { tool_name: "Write", tool_input: { file_path: input.path, content: input.content } }
    case "edit": {
      const edits = newStrings(editList(input.edits), "newText")
      if (typeof input.newText === "string") edits.push({ new_string: input.newText })
      return { tool_name: "MultiEdit", tool_input: { file_path: input.path, edits } }
    }
    default:
      return null
  }
}

/**
 * OpenCode tools. 1.x: bash/edit/write/multiedit with {filePath}, apply_patch.
 * 2.x renamed bash → shell and apply_patch → patch, and may send {path}.
 */
export function fromOpencode(tool: string, input: Input): GuardPayload | null {
  const file_path = input.filePath ?? input.path
  switch (tool) {
    case "bash":
    case "shell":
      return { tool_name: "Bash", tool_input: { command: String(input.command ?? "") } }
    case "edit":
      return { tool_name: "Edit", tool_input: { file_path, new_string: input.newString } }
    case "write":
      return { tool_name: "Write", tool_input: { file_path, content: input.content } }
    case "multiedit":
      return {
        tool_name: "MultiEdit",
        tool_input: { file_path, edits: newStrings(editList(input.edits), "newString") },
      }
    case "apply_patch":
    case "patch":
      return { tool_name: "apply_patch", tool_input: { command: String(input.patchText ?? input.patch ?? "") } }
    default:
      return null
  }
}

// A strict superset of the guard's triggers, so ordinary calls skip the python
// spawn. Widen it whenever guard-hook-bypass.py gains a rule.
const SHELL_HINT = /AI_STANDARDS_|--no-verify|\bcommit\b|hookspath/i

export function mightNeedGuard(p: GuardPayload): boolean {
  const i = p.tool_input
  if (p.tool_name === "Bash") return SHELL_HINT.test(String(i.command ?? ""))
  if (p.tool_name === "apply_patch") return String(i.command ?? "").includes("standards.env")
  return String(i.file_path ?? "").endsWith("standards.env")
}

export function guardScriptPath(env: NodeJS.ProcessEnv = process.env): string {
  const home = env.AIS_HOME || join(env.HOME || homedir(), ".config", "ai-standards")
  return join(home, "agent-hooks", "guard-hook-bypass.py")
}

function reasonFrom(stdout: string): string | null {
  try {
    const r = JSON.parse(stdout)?.hookSpecificOutput?.permissionDecisionReason
    return typeof r === "string" && r ? r : null
  } catch {
    return null
  }
}

/**
 * Runs the guard; resolves to its reason when the call is a bypass, else null.
 * Fails open (null) on a missing guard, missing python3, timeout or bad output,
 * like the python guard itself: a broken guard must not break every tool call.
 */
export function runGuard(
  payload: GuardPayload,
  script = guardScriptPath(),
  opts: { deny?: boolean; timeoutMs?: number } = {},
): Promise<string | null> {
  return new Promise((resolve) => {
    if (!existsSync(script)) return resolve(null)
    let out = ""
    let settled = false
    const finish = (v: string | null) => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      resolve(v)
    }
    const child = spawn("python3", opts.deny ? [script, "--deny"] : [script], {
      stdio: ["pipe", "pipe", "ignore"],
    })
    const timer = setTimeout(() => {
      child.kill()
      finish(null)
    }, opts.timeoutMs ?? 5000)
    child.stdout.on("data", (d) => (out += d))
    child.on("error", () => finish(null))
    child.on("close", () => finish(reasonFrom(out)))
    child.stdin.on("error", () => {})
    child.stdin.end(JSON.stringify({ hook_event_name: "PreToolUse", ...payload }))
  })
}
