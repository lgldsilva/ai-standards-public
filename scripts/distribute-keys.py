#!/usr/bin/env python3
"""
distribute-keys.py — Read auth.json from stdin and distribute API keys
to per-CLI config files (opencode.json, kilo.jsonc, crush.json).

Usage: cat auth.json | python3 distribute-keys.py [--dry-run]

Never prints/logs actual key values. Only reports count of keys patched per file.
"""
import json
import os
import re
import sys
import tempfile

DRY_RUN = "--dry-run" in sys.argv
HOME = os.environ.get("HOME", "/home/owner")


def atomic_write(path, data, mode=0o600):
    if DRY_RUN:
        return True
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w") as f:
            f.write(data)
        os.chmod(tmp, mode)
        os.rename(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return True


def deep_set(d, keys, value):
    for k in keys[:-1]:
        if k not in d or not isinstance(d.get(k), dict):
            d[k] = {}
        d = d[k]
    d[keys[-1]] = value


# ---------------------------------------------------------------------------
# opencode.json
# ---------------------------------------------------------------------------
OC_MAP = {
    "google":       ("google",          ["options", "apiKey"],                    False),
    "openrouter":   ("openrouter",      ["options", "headers", "Authorization"],  True),
    "ollama-cloud": ("ollama-cloud",    ["options", "headers", "Authorization"],  True),
    "deepseek":     ("deepseek",        ["options", "apiKey"],                    False),
    "zai":          ("zai-coding-plan",  ["options", "apiKey"],                    False),
}


def patch_opencode(auth, path):
    if not os.path.exists(path):
        return 0
    with open(path) as f:
        data = json.load(f)
    provs = data.get("provider", {})
    count = 0
    for auth_key, (prov_name, key_path, needs_bearer) in OC_MAP.items():
        entry = auth.get(auth_key)
        if entry is None:
            continue
        raw_key = entry.get("key") or entry.get("apiKey")
        if not raw_key:
            continue
        if prov_name not in provs:
            continue
        value = f"Bearer {raw_key}" if needs_bearer else raw_key
        deep_set(provs[prov_name], key_path, value)
        count += 1
    data["provider"] = provs
    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


# ---------------------------------------------------------------------------
# kilo.jsonc
# Strategy: Phase 1 locates the "provider" section via top-level brace tracking.
# Phase 2 scans within that section for known providers and patches apiKey.
# ---------------------------------------------------------------------------
KILO_MAP = {
    "google":       "google",
    "openrouter":   "openrouter",
    "ollama-cloud": "ollama-cloud",
    "deepseek":     "deepseek",
    "zai":          "zai",
    "fireworks-ai": "fireworks",
    "deepinfra":    "deepinfra",
}


def patch_kilo(auth, path):
    if not os.path.exists(path):
        return 0

    with open(path) as f:
        lines = f.readlines()

    expected = {}
    for auth_key, prov_name in KILO_MAP.items():
        entry = auth.get(auth_key)
        if entry is None:
            continue
        raw_key = entry.get("key") or entry.get("apiKey")
        if raw_key:
            expected[prov_name] = raw_key

    new_lines = list(lines)

    # ---- Phase 1: locate provider section ----
    brace_depth = 0
    in_prov_key = False
    prov_start = None
    prov_end = None

    for idx, line in enumerate(new_lines):
        stripped = line.strip()

        if prov_start is not None and prov_end is None:
            brace_depth += stripped.count("{") - stripped.count("}")
            if brace_depth <= 0:
                prov_end = idx + 1   # exclusive
            continue

        # Still seeking the provider section
        if re.match(r'^\s*"provider"\s*:', stripped):
            in_prov_key = True
        if in_prov_key and "{" in stripped:
            prov_start = idx + 1  # start AFTER this line
            brace_depth = 1       # the opening { is already consumed
            in_prov_key = False

    if prov_start is None or prov_end is None:
        return 0

    # ---- Phase 2: patch apiKey inside each known provider ----
    current_provider = None
    in_options = 0
    count = 0

    for idx in range(prov_start, prov_end):
        line = new_lines[idx]
        stripped = line.strip()
        line_net = stripped.count("{") - stripped.count("}")

        if current_provider is None:
            m = re.match(r'^\s*"([\w][\w-]*)"\s*:\s*\{?\s*$', stripped)
            if m:
                pname = m.group(1)
                if pname in expected:
                    current_provider = pname
                    in_options = 0
            continue

        if in_options == 0 and re.match(r'^\s*"options"\s*:\s*\{?\s*$', stripped):
            in_options = 1
            continue

        if in_options > 0:
            in_options += line_net

        if in_options == 1 and '"apiKey"' in stripped:
            idx_apos = line.index('"apiKey"') + len('"apiKey": "')
            rest = line[idx_apos:]
            if '"' in rest:
                close = rest.index('"')
                new_val = expected.get(current_provider)
                if new_val:
                    new_lines[idx] = line[:idx_apos] + new_val + rest[close:]
                    count += 1

        if in_options <= 0 and re.match(r'^\s*\}\s*,?\s*$', stripped):
            current_provider = None

    atomic_write(path, "".join(new_lines))
    return count


# ---------------------------------------------------------------------------
# crush.json — plain JSON, flat providers.api_key
# ---------------------------------------------------------------------------
CRUSH_MAP = {
    "google":       "google",
    "openrouter":   "openrouter",
    "ollama-cloud": "ollama-cloud",
    "deepseek":     "deepseek",
    "zai":          "zai",
    "fireworks-ai": "fireworks-ai",
    "deepinfra":    "deepinfra",
    "nvidia":       "nvidia",
    "neuralwatt":   "neuralwatt",
}


def patch_crush(auth, path):
    if not os.path.exists(path):
        return 0
    with open(path) as f:
        data = json.load(f)
    provs = data.get("providers", data)
    count = 0
    for auth_key, crush_name in CRUSH_MAP.items():
        entry = auth.get(auth_key)
        if entry is None:
            continue
        raw_key = entry.get("key") or entry.get("apiKey")
        if not raw_key:
            continue
        if crush_name not in provs:
            continue
        if not isinstance(provs[crush_name], dict):
            continue
        provs[crush_name]["api_key"] = raw_key
        count += 1
    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def main():
    try:
        auth = json.load(sys.stdin)
    except json.JSONDecodeError as e:
        print(f"ERROR: invalid auth.json from stdin: {e}", file=sys.stderr)
        sys.exit(1)

    total = 0
    results = []

    oc_path = os.path.join(HOME, ".config/opencode/opencode.json")
    c = patch_opencode(auth, oc_path)
    results.append(("opencode.json", c))
    total += c

    kilo_path = os.path.join(HOME, ".config/kilo/kilo.jsonc")
    c = patch_kilo(auth, kilo_path)
    results.append(("kilo.jsonc", c))
    total += c

    crush_path = os.path.join(HOME, ".config/crush/crush.json")
    c = patch_crush(auth, crush_path)
    results.append(("crush.json", c))
    total += c

    for name, count in results:
        print(f"  {name}: {count} key(s) patched")
    touched = len([r for r in results if r[1] > 0])
    print(f"Total: {total} keys distributed across {touched} file(s)")


if __name__ == "__main__":
    main()
