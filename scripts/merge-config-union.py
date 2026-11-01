#!/usr/bin/env python3
"""merge-config-union.py — merge JSON configs preserving host-only entries.

Usage: merge-config-union.py [--keys k1,k2] [--arrays a1,a2] [--keep-remote k1,k2] LOCAL REMOTE OUT

Semantics: LOCAL is the sync source (canonical) and wins on every key, EXCEPT:
  - keys in --keys (default: "providers"): shallow union at that top-level key —
    entries present only in REMOTE (host-specific) are preserved; on conflict the
    LOCAL entry wins wholesale.
  - keys in --arrays (default: none): list union with dedupe by canonical JSON —
    REMOTE elements missing from LOCAL are appended.
  - keys in --keep-remote (default: none): per-host values. REMOTE wins wholesale
    when it has the key; otherwise LOCAL's value stands.

If REMOTE is missing or invalid JSON, the result is LOCAL verbatim (plain sync).
LOCAL must be valid JSON (exit 2 otherwise — never push a broken source).

Used by sync-agentic-stack.sh (step 3a opencode.json, step 6g pi models.json) so
a Mac→host sync never clobbers host-only providers/plugins (e.g. zai-coding-plan
on the homeserver). Prints a one-line summary of what was preserved.
"""
import argparse
import json
import sys


def load(path, required):
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read().strip()
    except OSError as e:
        if required:
            print(f"error: cannot read {path}: {e}", file=sys.stderr)
            raise SystemExit(1) from e
        return None
    if not text:
        return {} if required else None
    try:
        return json.loads(text)
    except json.JSONDecodeError as e:
        if required:
            print(f"error: {path} is not valid JSON: {e}", file=sys.stderr)
            raise SystemExit(2) from e
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--keys", default="providers",
                    help="top-level dict keys to union (default: providers)")
    ap.add_argument("--arrays", default="",
                    help="top-level list keys to union (comma-separated)")
    ap.add_argument("--keep-remote", default="",
                    help="top-level keys whose REMOTE value wins (comma-separated)")
    ap.add_argument("local")
    ap.add_argument("remote")
    ap.add_argument("out")
    args = ap.parse_args()

    union_keys = [k for k in args.keys.split(",") if k]
    union_arrays = [k for k in args.arrays.split(",") if k]

    local = load(args.local, required=True)
    remote = load(args.remote, required=False) or {}
    if not isinstance(local, dict):
        raise SystemExit(f"error: {args.local} top level is not an object")
    if not isinstance(remote, dict):
        remote = {}

    merged = dict(local)
    kept_keys, kept_arrays = [], 0

    for key in union_keys:
        r = remote.get(key)
        if not isinstance(r, dict):
            continue
        result = dict(local.get(key) or {}) if isinstance(local.get(key), dict) else {}
        for name, value in r.items():
            if name not in result:
                result[name] = value
                kept_keys.append(f"{key}.{name}")
        merged[key] = result

    for key in union_arrays:
        r = remote.get(key)
        if not isinstance(r, list):
            continue
        result = list(local.get(key) or []) if isinstance(local.get(key), list) else []
        seen = {json.dumps(x, sort_keys=True) for x in result}
        for value in r:
            sig = json.dumps(value, sort_keys=True)
            if sig not in seen:
                result.append(value)
                seen.add(sig)
                kept_arrays += 1
        merged[key] = result

    for key in (k for k in args.keep_remote.split(",") if k):
        if key in remote:
            merged[key] = remote[key]
            kept_keys.append(key)

    try:
        with open(args.out, "w", encoding="utf-8") as f:
            json.dump(merged, f, indent=2, ensure_ascii=False)
            f.write("\n")
    except OSError as e:
        print(f"error: cannot write {args.out}: {e}", file=sys.stderr)
        raise SystemExit(1) from e

    summary = ",".join(kept_keys) if kept_keys else "none"
    print(f"preserved host-only: {summary} | array elements: {kept_arrays}")


if __name__ == "__main__":
    sys.exit(main())
