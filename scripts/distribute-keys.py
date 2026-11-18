#!/usr/bin/env python3
"""
distribute-keys.py — Read auth.json from stdin and distribute API keys
to per-CLI configs (opencode, kilo, crush, codex, env file).

Usage:
  cat ~/.local/share/opencode/auth.json | python3 distribute-keys.py
  cat auth.json | python3 distribute-keys.py --dry-run

Security:
  - Never prints/logs actual key values
  - Only reports counts per file
  - Writes configs with mode 0600
  - OAuth entries (openai, xai, github-copilot) are skipped
"""
from __future__ import annotations

import json
import os
import re
import sys
import tempfile
from pathlib import Path
from typing import Any

DRY_RUN = "--dry-run" in sys.argv
HOME = Path.home()  # portable: repo is shared across machines

# OAuth-only — never distribute
EXCLUDED = frozenset({"github-copilot", "openai", "xai"})

BASE_URLS: dict[str, str] = {
    "google": "https://generativelanguage.googleapis.com/v1beta",
    "openrouter": "https://openrouter.ai/api/v1",
    "ollama-cloud": "https://ollama.com/v1",
    "deepseek": "https://api.deepseek.com/v1",
    "zai": "https://api.z.ai/api/coding/paas/v4",
    "kimi": "https://api.kimi.com/coding/v1",
    "kimi-for-coding": "https://api.kimi.com/coding/v1",
    "opencode": "https://opencode.ai/zen/v1",
    "opencode-go": "https://opencode.ai/zen/go/v1",
    "fireworks-ai": "https://api.fireworks.ai/inference/v1",
    "nvidia": "https://integrate.api.nvidia.com/v1",
    "deepinfra": "https://api.deepinfra.com/v1/openai",
    "neuralwatt": "https://api.neuralwatt.com/v1",
    "xiaomi": "https://api.xiaomimimo.com/v1",
    "b-ai": "https://api.b.ai/v1",
}

# OpenCode provider id may differ from auth.json key
OC_PROVIDER_ID: dict[str, str] = {
    "zai": "zai-coding-plan",
    "kimi-for-coding": "kimi",
}

# crush provider id may differ
CRUSH_PROVIDER_ID: dict[str, str] = {
    "fireworks-ai": "fireworks-ai",
}

CRUSH_MODELS: dict[str, tuple[str, int]] = {
    "google": ("gemini-2.5-pro", 1_000_000),
    "openrouter": ("openrouter/auto", 200_000),
    "ollama-cloud": ("llama3.3", 128_000),
    "deepseek": ("deepseek-chat", 128_000),
    "zai": ("glm-4.5", 200_000),
    "kimi": ("k3", 1_048_576),
    "kimi-for-coding": ("k3", 1_048_576),
    "opencode": ("opencode-default", 128_000),
    "opencode-go": ("opencode-go-default", 128_000),
    "fireworks-ai": ("accounts/fireworks/models/llama-v3p3-70b-instruct", 128_000),
    "nvidia": ("meta/llama-3.1-70b-instruct", 128_000),
    "deepinfra": ("meta-llama/Meta-Llama-3.1-70B-Instruct", 128_000),
    "neuralwatt": ("neuralwatt-default", 128_000),
    "xiaomi": ("xiaomi-default", 128_000),
    "b-ai": ("qwen3.8-flash", 1_000_000),
}


def env_name(auth_key: str) -> str:
    return auth_key.upper().replace("-", "_") + "_API_KEY"


def atomic_write(path: Path, data: str, mode: int = 0o600) -> None:
    if DRY_RUN:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=str(path.parent), prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(data)
            if not data.endswith("\n"):
                f.write("\n")
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def load_api_keys(auth: dict[str, Any]) -> dict[str, str]:
    """Return {auth_key: api_key} for type=api entries only."""
    out: dict[str, str] = {}
    for name, entry in auth.items():
        if name in EXCLUDED:
            continue
        if not isinstance(entry, dict):
            continue
        if entry.get("type") != "api":
            continue
        key = entry.get("key") or entry.get("apiKey")
        if key and isinstance(key, str):
            out[name] = key
    return out


def deep_set(d: dict, keys: list[str], value: Any) -> None:
    cur = d
    for k in keys[:-1]:
        nxt = cur.get(k)
        if not isinstance(nxt, dict):
            nxt = {}
            cur[k] = nxt
        cur = nxt
    cur[keys[-1]] = value


def _read_json(path: Path) -> Any:
    """Load a JSON config; fail closed with a clear error instead of a traceback."""
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as e:
        print(f"error: could not read {path}: {e}", file=sys.stderr)
        raise SystemExit(1)


# ---------------------------------------------------------------------------
# opencode.json
# ---------------------------------------------------------------------------
def patch_opencode(keys: dict[str, str], path: Path) -> int:
    if not path.exists():
        return 0
    data = _read_json(path)
    provs: dict[str, Any] = data.setdefault("provider", {})
    count = 0
    for auth_key, api_key in keys.items():
        prov_id = OC_PROVIDER_ID.get(auth_key, auth_key)
        base = BASE_URLS.get(auth_key, "")
        # openrouter/ollama-cloud historically use Authorization header in this setup
        if auth_key in ("openrouter", "ollama-cloud"):
            if prov_id not in provs:
                provs[prov_id] = {
                    "npm": "@ai-sdk/openai-compatible",
                    "name": auth_key,
                    "options": {
                        "baseURL": base,
                        "headers": {"Authorization": f"Bearer {api_key}"},
                    },
                }
            else:
                deep_set(provs[prov_id], ["options", "headers", "Authorization"], f"Bearer {api_key}")
                if base:
                    deep_set(provs[prov_id], ["options", "baseURL"], base)
        else:
            if prov_id not in provs:
                provs[prov_id] = {
                    "npm": "@ai-sdk/openai-compatible" if auth_key != "google" else "@ai-sdk/google",
                    "name": auth_key,
                    "options": {"apiKey": api_key, "baseURL": base} if base else {"apiKey": api_key},
                }
                if auth_key == "google":
                    provs[prov_id]["options"] = {"apiKey": api_key}
            else:
                deep_set(provs[prov_id], ["options", "apiKey"], api_key)
                if base and auth_key != "google":
                    deep_set(provs[prov_id], ["options", "baseURL"], base)
        count += 1
    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


# ---------------------------------------------------------------------------
# kilo.jsonc — strip // comments then JSON
# ---------------------------------------------------------------------------
def _strip_jsonc_comments(text: str) -> str:
    # Remove // line comments not inside strings (simple heuristic)
    out_lines = []
    for line in text.splitlines(keepends=True):
        in_str = False
        esc = False
        i = 0
        cut = len(line)
        while i < len(line):
            ch = line[i]
            if esc:
                esc = False
            elif ch == "\\" and in_str:
                esc = True
            elif ch == '"':
                in_str = not in_str
            elif not in_str and ch == "/" and i + 1 < len(line) and line[i + 1] == "/":
                cut = i
                break
            i += 1
        out_lines.append(line[:cut] + ("\n" if line.endswith("\n") and cut < len(line) else ""))
    return "".join(out_lines)


def patch_kilo(keys: dict[str, str], path: Path) -> int:
    if not path.exists():
        return 0
    raw = path.read_text(encoding="utf-8")
    try:
        data = json.loads(_strip_jsonc_comments(raw))
    except json.JSONDecodeError:
        # fallback: try plain json
        data = json.loads(raw)
    provs: dict[str, Any] = data.setdefault("provider", {})
    count = 0
    for auth_key, api_key in keys.items():
        # kilo uses same ids as auth for most; map fireworks-ai → fireworks if present
        candidates = [auth_key]
        if auth_key == "fireworks-ai":
            candidates = ["fireworks", "fireworks-ai"]
        if auth_key == "zai":
            candidates = ["zai", "zai-coding-plan"]

        target = None
        for c in candidates:
            if c in provs:
                target = c
                break
        if target is None:
            target = candidates[0]
            base = BASE_URLS.get(auth_key, "")
            if auth_key == "google":
                provs[target] = {
                    "npm": "@ai-sdk/google",
                    "options": {"apiKey": api_key},
                }
            else:
                provs[target] = {
                    "npm": "@ai-sdk/openai-compatible",
                    "options": {"apiKey": api_key, "baseURL": base} if base else {"apiKey": api_key},
                }
        else:
            deep_set(provs[target], ["options", "apiKey"], api_key)
            base = BASE_URLS.get(auth_key, "")
            if base and auth_key != "google":
                deep_set(provs[target], ["options", "baseURL"], base)
        count += 1
    # Write as JSON (jsonc accepts JSON). Preserve is hard; valid JSON is safer.
    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


# ---------------------------------------------------------------------------
# crush.json
# ---------------------------------------------------------------------------
def patch_crush(keys: dict[str, str], path: Path) -> int:
    if not path.exists():
        return 0
    data = _read_json(path)

    # crush may store providers at top-level or under "providers"
    nested = "providers" in data and isinstance(data["providers"], dict)
    provs: dict[str, Any] = data["providers"] if nested else data

    # Don't overwrite non-provider top-level keys when flat
    reserved = {"mcp", "options", "lsp", "permissions", "models", "providers", "debug", "data"}

    count = 0
    for auth_key, api_key in keys.items():
        crush_id = CRUSH_PROVIDER_ID.get(auth_key, auth_key)
        base = BASE_URLS.get(auth_key, "")
        model_id, ctx = CRUSH_MODELS.get(auth_key, (f"{auth_key}-default", 128_000))

        if crush_id in reserved and not nested:
            # avoid clobbering reserved keys — force nested providers
            if "providers" not in data or not isinstance(data["providers"], dict):
                data["providers"] = {}
            nested = True
            provs = data["providers"]

        entry = provs.get(crush_id)
        if not isinstance(entry, dict):
            entry = {
                "type": "openai-compat",
                "base_url": base,
                "api_key": api_key,
                "models": [
                    {"id": model_id, "name": auth_key, "context_window": ctx}
                ],
            }
            provs[crush_id] = entry
        else:
            entry["api_key"] = api_key
            if base:
                entry["base_url"] = base
            if "type" not in entry:
                entry["type"] = "openai-compat"
            if "models" not in entry or not entry["models"]:
                entry["models"] = [
                    {"id": model_id, "name": auth_key, "context_window": ctx}
                ]
        count += 1

    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


# ---------------------------------------------------------------------------
# Codex config.toml — TOML-safe model_providers.* with required `name`
# ---------------------------------------------------------------------------
def patch_codex(keys: dict[str, str], path: Path) -> int:
    """Rewrite only [model_providers.*] blocks. Requires `name` field."""
    if not path.exists():
        return 0

    text = path.read_text(encoding="utf-8")

    # Remove existing [model_providers.*] sections (not nested tables under them)
    # Match from [model_providers.X] until next [section] at BOL
    pattern = re.compile(
        r"(?ms)^\[model_providers\.[^\]]+\]\s*\n(?:(?!^\[).*\n?)*"
    )
    cleaned = pattern.sub("", text).rstrip() + "\n"

    blocks: list[str] = []
    count = 0
    for auth_key, _api_key in sorted(keys.items()):
        base = BASE_URLS.get(auth_key, "")
        if not base:
            # Codex custom providers need a base_url
            continue
        en = env_name(auth_key)
        # `name` is REQUIRED by codex — empty name causes:
        #   Error loading config.toml: model_providers.X: provider name must not be empty
        blocks.append(
            f"\n[model_providers.{auth_key}]\n"
            f'name = "{auth_key}"\n'
            f'base_url = "{base}"\n'
            f'env_key = "{en}"\n'
            f'wire_api = "responses"\n'
        )
        count += 1

    if not blocks:
        return 0

    new_text = cleaned.rstrip() + "\n" + "".join(blocks)
    atomic_write(path, new_text)
    return count


# ---------------------------------------------------------------------------
# Env file for shell + codex env_key resolution
# ---------------------------------------------------------------------------
def patch_env_file(keys: dict[str, str], path: Path) -> int:
    lines = [
        "# Auto-generated by distribute-keys.py — DO NOT COMMIT",
        "# Sourced by shell rc. Mode 0600.",
        "",
    ]
    count = 0
    for auth_key, api_key in sorted(keys.items()):
        # Escape double-quotes in key values for shell
        safe = api_key.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$").replace("`", "\\`")
        lines.append(f'export {env_name(auth_key)}="{safe}"')
        count += 1
    lines.append("")
    atomic_write(path, "\n".join(lines))
    return count


def ensure_rc_sources(env_path: Path) -> list[str]:
    """Ensure shell rc files source the env file. Returns list of rc files touched."""
    source_line = f'[ -f "{env_path}" ] && . "{env_path}"'
    marker = "# agentic-api-keys (sync-agentic-stack)"
    touched: list[str] = []
    for rc_name in (".zshrc", ".bashrc", ".profile"):
        rc = HOME / rc_name
        if not rc.exists():
            continue
        content = rc.read_text(encoding="utf-8")
        if marker in content or str(env_path) in content:
            continue
        if rc.is_symlink():
            # A dotfiles-managed rc (e.g. ~/.zshrc -> dotfiles-scripts/zsh/zshrc):
            # os.replace would swap the link for a plain file and silently detach
            # it from the repo. The repo must source the env file itself.
            print(f"  ! {rc_name} is a symlink — not editing it; source {env_path} from the dotfiles repo",
                  file=sys.stderr)
            continue
        if DRY_RUN:
            touched.append(rc_name)
            continue
        addition = f"\n{marker}\n{source_line}\n"
        # Don't chmod 600 the whole rc — keep original mode, just append
        mode = rc.stat().st_mode & 0o777
        new_content = content.rstrip() + addition
        fd, tmp = tempfile.mkstemp(dir=str(rc.parent), prefix=f".{rc.name}.")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                f.write(new_content)
            os.chmod(tmp, mode)
            os.replace(tmp, rc)
        except Exception:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
        touched.append(rc_name)
    return touched


# ---------------------------------------------------------------------------
# ZCode (optional, Mac)
# ---------------------------------------------------------------------------
def patch_zcode(keys: dict[str, str], path: Path) -> int:
    if not path.exists():
        return 0
    data = _read_json(path)
    provs: dict[str, Any] = data.setdefault("provider", {})
    count = 0
    for auth_key, api_key in keys.items():
        base = BASE_URLS.get(auth_key, "")
        pid = f"builtin:{auth_key}"
        if pid in provs and isinstance(provs[pid], dict):
            deep_set(provs[pid], ["options", "apiKey"], api_key)
            if base:
                deep_set(provs[pid], ["options", "baseURL"], base)
        else:
            provs[pid] = {
                "name": auth_key,
                "kind": "openai" if auth_key != "google" else "google",
                "options": {"apiKey": api_key, "baseURL": base} if base else {"apiKey": api_key},
                "enabled": True,
                "source": "custom",
            }
        count += 1
    atomic_write(path, json.dumps(data, indent=2, ensure_ascii=False))
    return count


def main() -> int:
    try:
        auth = json.load(sys.stdin)
    except json.JSONDecodeError as e:
        print(f"ERROR: invalid auth.json from stdin: {e}", file=sys.stderr)
        return 1

    keys = load_api_keys(auth)
    if not keys:
        print("No API keys found (after excluding OAuth)")
        return 0

    if DRY_RUN:
        print(f"[dry-run] Would distribute {len(keys)} API key(s): {', '.join(sorted(keys))}")

    results: list[tuple[str, int]] = []

    n = patch_opencode(keys, HOME / ".config/opencode/opencode.json")
    results.append(("opencode.json", n))

    n = patch_kilo(keys, HOME / ".config/kilo/kilo.jsonc")
    results.append(("kilo.jsonc", n))

    n = patch_crush(keys, HOME / ".config/crush/crush.json")
    results.append(("crush.json", n))

    n = patch_codex(keys, HOME / ".codex/config.toml")
    results.append(("codex/config.toml", n))

    env_path = HOME / ".config/agentic-api-keys.env"
    n = patch_env_file(keys, env_path)
    results.append(("agentic-api-keys.env", n))

    rc_touched = ensure_rc_sources(env_path)
    if rc_touched:
        print(f"  shell rc sourced: {', '.join(rc_touched)}")

    n = patch_zcode(keys, HOME / ".zcode/v2/config.json")
    results.append(("zcode/v2/config.json", n))

    total = 0
    for name, count in results:
        print(f"  {name}: {count} key(s) {'would be ' if DRY_RUN else ''}patched")
        total += count
    touched = sum(1 for _, c in results if c > 0)
    print(f"Total: {total} key writes across {touched} target(s) ({len(keys)} unique API keys)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
