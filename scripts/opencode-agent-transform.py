#!/usr/bin/env python3
"""
opencode-agent-transform.py — Transform an opencode agent (.md) into another
harness's subagent format.

The canonical source is ai-standards/agents/*.md, written in the opencode shape:
    frontmatter: description, mode, model, variant, temperature, color,
                 permission.{bash,edit,...}
    body: markdown system prompt

Targets
-------
``--target pi``  → ~/.pi/agent/agents/*.md (consumed by the `subagent` extension)
    frontmatter: name, description, [model]
    model       kept only if in MODEL_ALLOW (empty ⇒ always dropped), so the
                subagent falls back to the pi settings defaultModel
    tools       omitted — pi uses its default toolset; restrict via the
                permission-gate extension, not inline RBAC
    DISCARDED:  mode, variant, temperature, color, permission

``--target claude`` → ~/.claude/agents/*.md
    frontmatter: name, description, tools, [color]
    tools       derived from ``permission.edit``: every agent gets the read/exec
                base set, and only ``edit: allow`` additionally gets Edit+Write.
                This is the closest honest mapping — Claude's ``tools`` is a list
                of tool NAMES, while opencode's ``permission.bash`` is a glob
                allow-list of shell COMMANDS. That per-command RBAC has no Claude
                equivalent and is deliberately not faked.
    color       opencode's semantic names mapped onto Claude's palette
    model       taken from CLAUDE_MODEL_BY_AGENT, never from the frontmatter: a
                pinned opencode model (``openai/gpt-5.6-terra``) is not a Claude
                model id. Agents not listed inherit the session model.
    DISCARDED:  mode, variant, temperature, permission.bash

``--target zcode`` → ~/.zcode/agents/*.md
    frontmatter: name, description, [color], injectAgentsMd: true
    color       same palette mapping as claude (ZCode accepts the same names)
    model       always dropped: ZCode model ids are account/provider specific
                (``account:zai-start-plan/GLM-5.3-Flash``) and drift with the
                active plan; the subagent inherits the session default instead
    tools       omitted — ZCode has no ``tools`` allow-list field; restriction
                is expressed in the agent body, as the native cavecrew agents do
    injectAgentsMd always set: ZCode injects ~/.zcode/AGENTS.md (the managed
                ai-standards block) into the subagent context only with it
    DISCARDED:  mode, variant, temperature, permission, model

In all cases the body is preserved byte for byte — it is already a complete
system prompt.

YAML parsing is done with a tiny hand-written parser (no PyYAML dependency) that
understands the opencode agent frontmatter subset: `key: value` pairs, quoted or
unquoted values, and one level of nesting (the `permission:` block). Multi-line
plain scalars are NOT supported — descriptions in this repo are single-line.

Exit codes:
    0  success
    1  bad usage / missing file / unparseable frontmatter
    2  --check drift

Usage:
    opencode-agent-transform.py --target pi <input.md>                  # stdout
    opencode-agent-transform.py --target claude <input.md> -o <out.md>
    opencode-agent-transform.py --target zcode <input.md> -o <out.md>
    opencode-agent-transform.py --target pi <input.md> --check <ref.md>
"""
from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

# Models that the pi runtime recognises natively. Anything else (e.g. opencode's
# "deepseek/deepseek-v4-flash" provider/model form) is dropped so the subagent
# falls back to the pi settings default. Extend this set if you configure more
# models in ~/.pi/agent/settings.json that you want agents to pin explicitly.
MODEL_ALLOW: set[str] = set()

# Claude subagent tool sets. Base = read + execute, which every managed agent
# needs. Only agents whose opencode frontmatter says ``edit: allow`` also get
# the mutating tools.
CLAUDE_TOOLS_BASE = ["Glob", "Grep", "Read", "Bash"]
CLAUDE_TOOLS_EDIT = ["Edit", "Write"]

# Antigravity subagent tool sets: native tool names (migrate-agent-settings).
AGY_TOOLS_BASE = ["read_file", "run_command", "manage_task", "search_web"]
AGY_TOOLS_EDIT = ["edit_file", "write_file"]

# Claude model tier per agent. Without one a subagent inherits the session model,
# so a lookup agent would run on Opus. Judgment-heavy agents stay out of this map
# on purpose and inherit.
CLAUDE_MODEL_BY_AGENT = {
    "librarian": "haiku",
    "devops": "sonnet",
    "git-ops": "sonnet",
    "tester": "sonnet",
}

# opencode uses semantic colour names; Claude expects palette names.
# Anything unmapped is dropped rather than guessed.
CLAUDE_COLOR_MAP = {
    "info": "blue",
    "warning": "yellow",
    "error": "red",
    "success": "green",
    "primary": "purple",
    "secondary": "cyan",
}


# --------------------------------------------------------------------------- #
# Minimal YAML frontmatter parser (opencode-agent subset only)
# --------------------------------------------------------------------------- #
def parse_frontmatter(text: str) -> tuple[dict, str]:
    """Split a markdown file into (frontmatter_dict, body).

    Frontmatter is the block between the first two lines that are exactly ``---``.
    Returns ({}, full_text) if there is no frontmatter.
    """
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return {}, text
    # find closing ---
    end = None
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            end = i
            break
    if end is None:
        return {}, text
    fm_lines = lines[1:end]
    body = "\n".join(lines[end + 1 :])
    return _parse_yaml_block(fm_lines), body


def _strip_quotes(v: str) -> str:
    v = v.strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
        return v[1:-1]
    return v


def _parse_yaml_block(lines: list[str]) -> dict:
    """Parse a flat-ish YAML block: top-level ``key: value`` and one nesting level.

    Handles the opencode agent shape: ``description``, ``mode``, ``model``, plus
    the nested ``permission:`` → ``  bash:`` → ``    "cmd": allow`` block (which
    we read but discard during the pi transform).
    """
    out: dict = {}
    i = 0
    n = len(lines)
    while i < n:
        raw = lines[i]
        # blank or comment
        if not raw.strip() or raw.lstrip().startswith("#"):
            i += 1
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        if indent != 0:
            # a stray indented line outside a known parent — skip defensively
            i += 1
            continue
        if ":" not in raw:
            i += 1
            continue
        key, _, val = raw.partition(":")
        key = key.strip()
        val = val.strip()
        if val == "":
            # nested block: consume following more-indented lines
            sub: dict = {}
            j = i + 1
            while j < n:
                sub_raw = lines[j]
                if not sub_raw.strip():
                    j += 1
                    continue
                sub_indent = len(sub_raw) - len(sub_raw.lstrip(" "))
                if sub_indent <= indent:
                    break
                # sub-block line; we only need flat key:val under it (e.g. bash:)
                if ":" in sub_raw:
                    sk, _, sv = sub_raw.partition(":")
                    sub[sk.strip()] = _strip_quotes(sv)
                j += 1
            out[key] = sub
            i = j
        else:
            out[key] = _strip_quotes(val)
            i += 1
    return out


# --------------------------------------------------------------------------- #
# Transform
# --------------------------------------------------------------------------- #
def _yaml_str(s: str) -> str:
    # Always double-quote: values contain em dashes, colons, parens, commas.
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


QUOTED_KEYS = ("description", "model")


def _render(fields: list[tuple[str, str]], body: str) -> str:
    lines = [f"{k}: {_yaml_str(v) if k in QUOTED_KEYS else v}" for k, v in fields]
    # Preserve the body exactly (it is already a complete system prompt).
    return "---\n" + "\n".join(lines) + "\n---\n" + body.lstrip("\n")


def _to_pi(fm: dict, name: str, description: str, body: str) -> str:
    fields: list[tuple[str, str]] = [("name", name), ("description", description)]
    model = str(fm.get("model", "")).strip()
    # Whitelist semantics: keep the model ONLY if it appears in MODEL_ALLOW.
    # An empty set drops everything so the subagent falls back to the pi
    # settings defaultModel — safer than forwarding an opencode "provider/model"
    # string the pi runtime does not recognise.
    if model and model in MODEL_ALLOW:
        fields.append(("model", model))
    return _render(fields, body)


def _to_claude(fm: dict, name: str, description: str, body: str) -> str:
    permission = fm.get("permission")
    edit = ""
    if isinstance(permission, dict):
        edit = str(permission.get("edit", "")).strip().lower()

    tools = list(CLAUDE_TOOLS_BASE)
    if edit == "allow":
        tools += CLAUDE_TOOLS_EDIT

    fields: list[tuple[str, str]] = [
        ("name", name),
        ("description", description),
        ("tools", ", ".join(tools)),
    ]
    model = CLAUDE_MODEL_BY_AGENT.get(name)
    if model:
        fields.append(("model", model))
    color = CLAUDE_COLOR_MAP.get(str(fm.get("color", "")).strip().lower())
    if color:
        fields.append(("color", color))
    return _render(fields, body)


def _to_zcode(fm: dict, name: str, description: str, body: str) -> str:
    fields: list[tuple[str, str]] = [
        ("name", name),
        ("description", description),
    ]
    color = CLAUDE_COLOR_MAP.get(str(fm.get("color", "")).strip().lower())
    if color:
        fields.append(("color", color))
    # injectAgentsMd must render as a bare YAML boolean, so it goes through
    # _render unquoted (not in QUOTED_KEYS) and ZCode parses it as true.
    fields.append(("injectAgentsMd", "true"))
    return _render(fields, body)


def _to_antigravity(fm: dict, name: str, description: str, body: str) -> str:
    permission = fm.get("permission")
    edit = ""
    if isinstance(permission, dict):
        edit = str(permission.get("edit", "")).strip().lower()

    tools = list(AGY_TOOLS_BASE)
    if edit == "allow":
        tools += AGY_TOOLS_EDIT

    fields: list[tuple[str, str]] = [
        ("name", name),
        ("description", description),
        ("subagent", "true"),
        ("mainAgent", "false"),
        ("tools", "[" + ", ".join(tools) + "]"),
    ]
    return _render(fields, body)


TARGETS = {
    "antigravity": _to_antigravity,
    "claude": _to_claude,
    "pi": _to_pi,
    "zcode": _to_zcode,
}


def transform_agent(src: Path, name: str, target: str = "pi") -> str:
    """Read an opencode agent file and return the <target> equivalent as text."""
    if target not in TARGETS:
        raise ValueError(f"unknown target {target!r}; expected one of {sorted(TARGETS)}")

    text = src.read_text(encoding="utf-8")
    fm, body = parse_frontmatter(text)
    if not fm:
        raise ValueError(f"{src}: no YAML frontmatter found")

    description = fm.get("description", "").strip()
    if not description:
        raise ValueError(f"{src}: frontmatter missing 'description'")

    return TARGETS[target](fm, name, description, body)


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0] if __doc__ else "")
    p.add_argument("input", type=Path, help="opencode agent .md")
    p.add_argument(
        "--target",
        choices=sorted(TARGETS),
        default="pi",
        help="output format (default: pi, for backwards compatibility)",
    )
    p.add_argument("-o", "--output", type=Path, help="write here (default: stdout)")
    p.add_argument(
        "--check",
        type=Path,
        help="compare generated output to this reference; exit 0 if equal, 2 if drift",
    )
    args = p.parse_args(argv)

    if not args.input.is_file():
        print(f"input not found: {args.input}", file=sys.stderr)
        return 1

    name = args.input.stem
    try:
        result = transform_agent(args.input, name, args.target)
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1

    if args.check:
        ref = args.check.read_text(encoding="utf-8") if args.check.is_file() else ""
        if ref == result:
            return 0
        # print unified diff to stderr for visibility
        import difflib

        for line in difflib.unified_diff(
            ref.splitlines(keepends=True),
            result.splitlines(keepends=True),
            fromfile=str(args.check),
            tofile="<generated>",
            n=2,
        ):
            sys.stderr.write(line)
        return 2

    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(result, encoding="utf-8")
    else:
        sys.stdout.write(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
