#!/usr/bin/env bash
# spec-init.sh — wires GitHub spec-kit into a project under the ai-standards rules.
# Idempotent. Never overwrites an existing .specify/ scaffold.
#
#   spec-init.sh [--check|--dry-run] [--integration <agent>] [path]
#
#   --check          report drift only; change nothing (exit 1 if drift)
#   --dry-run        show what would change, without writing
#   --integration    agent integration for `specify init` (default: claude);
#                    ignored when .specify/ already exists. `--ai` is accepted as
#                    an alias — spec-kit renamed the flag in 0.9.
#   --force          allow `specify init --here` to MERGE INTO a non-empty
#                    directory (it may overwrite existing files). Required for
#                    any real project; deliberately not the default.
#   path             project root (default: current directory)
#
# What it does:
#   1. checks the specify CLI is available
#   2. runs `specify init --here` if the project has no .specify/ yet
#   3. seeds .specify/memory/constitution.md from the ai-standards template
#      ONLY while it is still the upstream placeholder — a filled constitution is
#      never clobbered
#   4. installs/refreshes .specify/extensions.yml (ai-standards gate hooks)
#
# See core/85-spec-driven.md (when to use SDD) and ref/95-spec-kit.md (how it works).
set -uo pipefail

AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
TPL_DIR="$AIS_HOME/templates/spec-kit"

MODE="apply"; AI_AGENT="claude"; TARGET=""; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check)   MODE="check"; shift ;;
    --dry-run) MODE="dry";   shift ;;
    --force)   FORCE=1;      shift ;;
    --integration|--ai) AI_AGENT="${2:?--integration needs an agent name}"; shift 2 ;;
    -h|--help) sed -n '2,24p' "${BASH_SOURCE[0]}"; exit 0 ;;
    -*)        echo "unknown option: $1" >&2; exit 2 ;;
    *)         TARGET="$1"; shift ;;
  esac
done
TARGET="$(cd "${TARGET:-.}" 2>/dev/null && pwd)" || { echo "path not found" >&2; exit 2; }

c_g=$'\033[32m'; c_y=$'\033[33m'; c_d=$'\033[2m'; c_r=$'\033[31m'; c_x=$'\033[0m'
[ -t 1 ] || { c_g=''; c_y=''; c_d=''; c_r=''; c_x=''; }
DRIFT=0
ok()   { printf '  %s✓%s %s\n' "$c_g" "$c_x" "$*"; }
skip() { printf '  %s·%s %s\n' "$c_d" "$c_x" "$*"; }
chg()  { printf '  %s~%s %s\n' "$c_y" "$c_x" "$*"; DRIFT=1; }
bad()  { printf '  %s✗%s %s\n' "$c_r" "$c_x" "$*"; }

echo "ai-standards spec-init  [$MODE]  project: $TARGET"

# ── 0. templates present ─────────────────────────────────────────────────────
for f in constitution.md extensions.yml; do
  [ -f "$TPL_DIR/$f" ] || { bad "template missing: $TPL_DIR/$f"; exit 1; }
done

# ── 1. specify CLI ───────────────────────────────────────────────────────────
if ! command -v specify >/dev/null 2>&1; then
  bad "specify CLI not found — install with: uv tool install specify-cli"
  exit 1
fi
ok "specify $(specify --version 2>/dev/null | tr -d '\r' | tail -1 || echo present)"

# ── 2. scaffold ──────────────────────────────────────────────────────────────
SPECIFY_DIR="$TARGET/.specify"
if [ -d "$SPECIFY_DIR" ]; then
  ok ".specify/ already present (not re-initialising)"
else
  case "$MODE" in
    check|dry) chg ".specify/ missing: would run 'specify init --here --integration $AI_AGENT'" ;;
    apply)
      git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { bad "not a git repository — specify init expects one"; exit 1; }
      # `specify init --here` refuses a non-empty directory unless --force, and
      # cannot prompt when stdin is not a TTY. Any real project is non-empty, so
      # rather than forcing an overwrite behind the user's back we stop and say so.
      init_args=(init --here --integration "$AI_AGENT")
      if [ "$FORCE" -eq 1 ]; then
        init_args+=(--force)
      elif [ -n "$(find "$TARGET" -mindepth 1 -maxdepth 1 ! -name '.git' -print -quit 2>/dev/null)" ]; then
        bad "$TARGET is not empty: 'specify init --here' would merge templates into it"
        bad "and may overwrite existing files. Re-run with --force if that is intended."
        exit 1
      fi
      ( cd "$TARGET" && specify "${init_args[@]}" ) \
        && chg ".specify/ created (--integration $AI_AGENT)" \
        || { bad "specify init failed"; exit 1; }
      ;;
  esac
fi

# ── 3. constitution ──────────────────────────────────────────────────────────
# Seed only while it is still the upstream placeholder. A constitution someone
# actually wrote is project-owned and is never overwritten from here.
CONST="$SPECIFY_DIR/memory/constitution.md"
if [ ! -f "$CONST" ]; then
  case "$MODE" in
    check|dry) chg "constitution absent: would seed from ai-standards template" ;;
    apply)
      mkdir -p "$(dirname "$CONST")" && cp "$TPL_DIR/constitution.md" "$CONST" \
        && chg "constitution seeded from ai-standards" ;;
  esac
elif grep -q '\[PRINCIPLE_1_NAME\]' "$CONST" 2>/dev/null; then
  case "$MODE" in
    check|dry) chg "constitution is the blank upstream template: would seed it" ;;
    apply)
      cp "$TPL_DIR/constitution.md" "$CONST" \
        && chg "constitution seeded from ai-standards (was the blank template)" ;;
  esac
elif grep -q 'Seeded from \*\*ai-standards\*\*' "$CONST" 2>/dev/null; then
  if cmp -s "$TPL_DIR/constitution.md" "$CONST"; then
    ok "constitution matches the ai-standards template"
  else
    skip "constitution derives from ai-standards but was customised — left alone"
  fi
else
  skip "constitution is project-authored — left alone (must not contradict core/*.md)"
fi

# ── 4. extension hooks ───────────────────────────────────────────────────────
EXT="$SPECIFY_DIR/extensions.yml"
if [ -f "$EXT" ] && cmp -s "$TPL_DIR/extensions.yml" "$EXT"; then
  ok "extensions.yml up to date (ai-standards gate hooks)"
elif [ -f "$EXT" ] && ! grep -q 'managed by ai-standards' "$EXT" 2>/dev/null; then
  # Someone else's hooks live here; merging YAML blindly would lose them.
  chg "extensions.yml exists and is NOT managed by ai-standards — merge the hooks from $TPL_DIR/extensions.yml by hand"
else
  case "$MODE" in
    check|dry) chg "extensions.yml: would install ai-standards gate hooks" ;;
    apply)
      mkdir -p "$SPECIFY_DIR" && cp "$TPL_DIR/extensions.yml" "$EXT" \
        && chg "extensions.yml installed (before_plan/before_tasks/before_implement)" ;;
  esac
fi

echo
if [ "$MODE" = "check" ] && [ "$DRIFT" -ne 0 ]; then
  echo "${c_y}drift detected — run bin/spec-init.sh to apply.${c_x}"; exit 1
fi
echo "${c_g}spec-init complete.${c_x}"
