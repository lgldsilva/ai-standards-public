#!/usr/bin/env python3
"""Claude Code PreToolUse guard: route git-hook bypasses through the human.

The ai-standards git hooks enforce "no commit to main", pull-before-commit and
the quality gates, but an agent can sidestep them from inside a tool call:

  - AI_STANDARDS_SKIP / AI_STANDARDS_ALLOW_SKIP / AI_STANDARDS_SKIP_REASON
  - git --no-verify (or `git commit -n`)
  - git -c core.hooksPath=... / git config core.hooksPath ...
  - enabling AI_STANDARDS_ALLOW_SKIP in standards.env via Edit/Write

core/30-git-workflow.md §7 allows a bypass only when the user authorizes it in
the current session, so this hook answers "ask" (a permission prompt the human
must accept), never a silent allow or a hard deny. Anything it cannot parse is
let through: a broken guard must not break every Bash call.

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


def check(payload: dict) -> str | None:
    """Return the reason to ask the human, or None to stay out of the way."""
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
    return None


def main() -> int:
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
                    "permissionDecision": "ask",
                    "permissionDecisionReason": (
                        f"ai-standards: this {reason}. Allowed only with explicit user "
                        "authorization in this session (core/30-git-workflow.md §7). "
                        "Fix the failing gate instead, or ask the user."
                    ),
                }
            },
            sys.stdout,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
