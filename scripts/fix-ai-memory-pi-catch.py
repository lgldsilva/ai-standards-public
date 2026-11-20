#!/usr/bin/env python3
"""
fix-ai-memory-pi-catch.py — repair the unbound `catch {` in ai-memory's
generated pi extension (homelab#66).

`ai-memory install-hooks --agent pi --apply` (3.4.5) emits blocks like

    } catch { if (!["ENOENT", "ENOTDIR", "EISDIR"].includes((e as { code?: string })?.code ?? "")) return true; }

where the block body references `e` but the catch clause binds nothing, so any
hit throws "ReferenceError: e is not defined" and `pi -p` becomes unusable.
Running install-hooks again re-breaks the file, which is why the repair lives
as a post-install step in bin/sync-agents.sh.

Rule: every UNBOUND catch (`catch {`) whose balanced block references the bare
identifier `e` gains the binding (`catch (e) {`). Catches that never use `e` —
the generator's legitimate unbound catches — and already-bound clauses
(`catch (e)`, `catch (_e)`, ...) stay untouched, which makes the rewrite
idempotent. Only the known generated shape is exercised; nested unbound
catches inside another catch's body are not rewritten (the generator does not
emit them).

Usage:
    fix-ai-memory-pi-catch.py --check FILE   report without writing: "broken"/"clean"
    fix-ai-memory-pi-catch.py FILE           fix in place: "fixed <n>" or "clean"

Exit codes: 0 ok, 2 on I/O errors.
"""
import re
import sys

CATCH_UNBOUND = re.compile(r"\bcatch\s*\{")
BARE_E = re.compile(r"\be\b")


def fix_text(text: str) -> tuple[str, int]:
    """Rewrite unbound catches that reference `e`; returns (text, fixed_count)."""
    out: list[str] = []
    pos = 0
    fixed = 0
    while True:
        m = CATCH_UNBOUND.search(text, pos)
        if m is None:
            out.append(text[pos:])
            break
        open_brace = m.end() - 1  # index of the '{' opening the catch block
        depth = 0
        close = -1
        for i in range(open_brace, len(text)):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    close = i
                    break
        if close == -1:  # unterminated block: leave the rest verbatim
            out.append(text[pos:])
            break
        body = text[open_brace + 1 : close]
        out.append(text[pos : m.start()])
        head = text[m.start() : open_brace + 1]
        if BARE_E.search(body):
            out.append(CATCH_UNBOUND.sub("catch (e) {", head, count=1))
            fixed += 1
        else:
            out.append(head)
        out.append(text[open_brace + 1 : close + 1])  # body + closing brace
        pos = close + 1
    return "".join(out), fixed


def main(argv: list[str]) -> int:
    args = argv[1:]
    check_only = False
    if args and args[0] == "--check":
        check_only = True
        args = args[1:]
    if len(args) != 1:
        print("usage: fix-ai-memory-pi-catch.py [--check] FILE", file=sys.stderr)
        return 2
    path = args[0]
    try:
        with open(path, "r", encoding="utf-8") as fh:
            text = fh.read()
    except OSError as exc:
        print(f"fix-ai-memory-pi-catch: cannot read {path}: {exc}", file=sys.stderr)
        return 2

    new_text, fixed = fix_text(text)
    if check_only:
        print("broken" if fixed else "clean")
        return 0
    if fixed:
        try:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(new_text)
        except OSError as exc:
            print(f"fix-ai-memory-pi-catch: cannot write {path}: {exc}", file=sys.stderr)
            return 2
        print(f"fixed {fixed}")
    else:
        print("clean")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
