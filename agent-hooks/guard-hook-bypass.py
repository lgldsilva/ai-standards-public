#!/usr/bin/env python3
"""PreToolUse guard: route git-hook bypasses through the human.

The ai-standards git hooks enforce "no commit to main", pull-before-commit and
the quality gates, but an agent can sidestep them from inside a tool call:

  - AI_STANDARDS_SKIP / AI_STANDARDS_ALLOW_SKIP / AI_STANDARDS_SKIP_REASON
  - git --no-verify (or `git commit -n`)
  - git -c core.hooksPath=... / git config core.hooksPath ...
  - enabling AI_STANDARDS_ALLOW_SKIP in standards.env via Edit/Write/apply_patch

core/30-git-workflow.md §7 allows a bypass only when the user authorizes it in
the current session. Claude Code answers "ask" (a permission prompt the human
must accept). Codex does not implement "ask" yet: the hook run would fail and
the call would go through, so `--deny` answers "deny" instead and the agent must
ask the user. Anything it cannot parse is let through: a broken guard must not
break every Bash call.

Reads the hook payload on stdin; prints the decision JSON on stdout.
"""
from __future__ import annotations

import json
import re
import sys

_BASH_RULES: list[tuple[re.Pattern[str], str]] = [
    (
        re.compile(r"\bAI_STANDARDS_(?:ALLOW_SKIP|SKIP|SKIP_REASON)\s*="),
        "sets AI_STANDARDS_SKIP/ALLOW_SKIP (git hook bypass)",
    ),
    (
        re.compile(r"\bgit\b[^|;&\n]*\s--no-verify\b"),
        "runs git with --no-verify (skips the ai-standards hooks)",
    ),
    (
        re.compile(r"\bgit\b[^|;&\n]*?\scommit\b[^|;&\n]*?\s-(?!-)[a-zA-Z]*n[a-zA-Z]*(?=\s|$)"),
        "runs git commit -n (short for --no-verify)",
    ),
    (
        re.compile(r"\bgit\b[^|;&\n]*(?:-c\s*core\.hooksPath\s*=|\bconfig\b[^|;&\n]*\bcore\.hooksPath\b)", re.I),
        "overrides core.hooksPath (disables the ai-standards hooks)",
    ),
]

_ALLOW_SKIP_ENABLE = re.compile(r"\bAI_STANDARDS_ALLOW_SKIP\s*=\s*['\"]?1")


def _edit_texts(tool_input: dict) -> list[str]:
    texts = [tool_input.get("content", ""), tool_input.get("new_string", "")]
    texts += [e.get("new_string", "") for e in tool_input.get("edits", []) or []]
    return [t for t in texts if isinstance(t, str)]


def _patch_edits(patch: str) -> list[tuple[str, str]]:
    """(path, added lines) for each Add/Update section of an apply_patch body."""
    sections: list[tuple[str, str]] = []
    path: str | None = None
    added: list[str] = []
    for line in patch.splitlines():
        header = re.match(r"\*\*\* (?:Add|Update) File: (.+)$", line)
        if header or line.startswith("*** "):
            if path is not None:
                sections.append((path, "\n".join(added)))
            path = header.group(1).strip() if header else None
            added = []
        elif path is not None and line.startswith("+"):
            added.append(line[1:])
    if path is not None:
        sections.append((path, "\n".join(added)))
    return sections


def check(payload: dict) -> str | None:
    """Return the reason to stop or ask the human, or None to stay out of the way."""
    tool = payload.get("tool_name", "")
    tool_input = payload.get("tool_input") or {}
    if tool == "Bash":
        command = tool_input.get("command", "")
        for pattern, reason in _BASH_RULES:
            if pattern.search(command):
                return reason
    elif tool in ("Edit", "Write", "MultiEdit"):
        path = str(tool_input.get("file_path", ""))
        if path.endswith("standards.env") and any(_ALLOW_SKIP_ENABLE.search(t) for t in _edit_texts(tool_input)):
            return "enables AI_STANDARDS_ALLOW_SKIP in standards.env"
    elif tool == "apply_patch":
        for path, added in _patch_edits(str(tool_input.get("command", ""))):
            if path.endswith("standards.env") and _ALLOW_SKIP_ENABLE.search(added):
                return "enables AI_STANDARDS_ALLOW_SKIP in standards.env"
    return None


def _message(reason: str, deny: bool) -> str:
    if deny:
        return (
            f"ai-standards: this {reason}. Bypasses are blocked in this harness because it "
            "cannot ask the human in the session. Fix the failing gate instead, or ask the "
            "user to run the bypass themselves (core/30-git-workflow.md §7)."
        )
    return (
        f"ai-standards: this {reason}. Allowed only with explicit user "
        "authorization in this session (core/30-git-workflow.md §7). "
        "Fix the failing gate instead, or ask the user."
    )


def main() -> int:
    deny = "--deny" in sys.argv[1:]
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0
    if not isinstance(payload, dict):
        return 0
    reason = check(payload)
    if reason:
        json.dump(
            {
                "hookSpecificOutput": {
                    "hookEventName": "PreToolUse",
                    "permissionDecision": "deny" if deny else "ask",
                    "permissionDecisionReason": _message(reason, deny),
                }
            },
            sys.stdout,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
