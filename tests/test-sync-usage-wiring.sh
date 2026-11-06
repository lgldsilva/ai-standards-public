#!/usr/bin/env bash
# test-sync-usage-wiring.sh — usage-limit wiring in bin/sync-agents.sh.
#   Codex   [tui] status_line: absent → managed list; exactly the previous managed
#           default → migrated; any other user list → untouched; re-run is a no-op.
#   Copilot footer.showQuota: absent/null → true; explicit true/false → kept.
#   Gemini  ui.footer.items: the quota item is already in the derived default footer,
#           so sync must not write ui.footer (guard against an accidental write).
# Every sync runs against a temp HOME; real harness configs are never touched.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYNC="$AIS_HOME/bin/sync-agents.sh"

command -v jq >/dev/null 2>&1 || { echo "jq required"; exit 1; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/ais-usage.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

c_g=$'\033[32m'; c_r=$'\033[31m'; c_0=$'\033[0m'
FAILED=0
pass() { printf '  %s✓%s %s\n' "$c_g" "$c_0" "$*"; }
fail() { printf '  %s✗%s %s\n' "$c_r" "$c_0" "$*"; FAILED=1; }
check_that() { local desc="$1"; shift; if "$@"; then pass "$desc"; else fail "$desc"; fi; }
not() { ! "$@"; }

# Spec constants (pinned on purpose: a change here is a deliberate behaviour change).
CODEX_NEW='status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size", "five-hour-limit", "weekly-limit"]'
CODEX_OLD='status_line = ["current-dir", "git-branch", "model-with-reasoning", "context-used", "context-remaining", "context-window-size"]'

# Fresh temp HOME with the harness dirs the wiring looks at.
new_home() {
  local h
  h="$(mktemp -d "$TMP/home.XXXXXX")"
  mkdir -p "$h/.codex" "$h/.copilot" "$h/.gemini"
  printf '%s' "$h"
}

# sync_as HOME [--check]: runs sync with HOME redirected; output on stdout.
sync_as() {
  local h="$1" flag="${2:-}"
  if [ -n "$flag" ]; then
    HOME="$h" AI_STANDARDS_HOME="$AIS_HOME" bash "$SYNC" "$flag" 2>&1
  else
    HOME="$h" AI_STANDARDS_HOME="$AIS_HOME" bash "$SYNC" 2>&1
  fi
}

# ── Codex ────────────────────────────────────────────────────────────────────
echo "▶ Codex [tui] status_line"

h="$(new_home)"; f="$h/.codex/config.toml"
sync_as "$h" >/dev/null
check_that "absent file → created with [tui] and the 8-item list" \
  bash -c "grep -qFx '[tui]' '$f' && grep -qFx '$CODEX_NEW' '$f'"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\nscreen_reader_detection_done = true\n\n[profiles.work]\nmodel = "gpt"\n' > "$f"
sync_as "$h" >/dev/null
check_that "[tui] without status_line → list inserted inside [tui]" \
  bash -c "awk '/^\\[profiles.work\\]/{exit} {print}' '$f' | grep -qFx '$CODEX_NEW'"
check_that "  user keys and later tables preserved" \
  bash -c "grep -qFx 'screen_reader_detection_done = true' '$f' && grep -qF '[profiles.work]' '$f'"

h="$(new_home)"; f="$h/.codex/config.toml"
printf 'model = "gpt"\n' > "$f"
sync_as "$h" >/dev/null
check_that "no [tui] table → [tui] appended with the list" \
  bash -c "grep -qFx '[tui]' '$f' && grep -qFx '$CODEX_NEW' '$f' && grep -qFx 'model = \"gpt\"' '$f'"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\nscreen_reader_detection_done = true\n%s\n\n[profiles.work]\nmodel = "gpt"\n' "$CODEX_OLD" > "$f"
sync_as "$h" >/dev/null
check_that "exact old managed default → migrated to the 8-item list" grep -qFx "$CODEX_NEW" "$f"
check_that "  old managed line gone (exactly one status_line key)" \
  bash -c "! grep -qFx '$CODEX_OLD' '$f' && [ \"\$(grep -c '^status_line' '$f')\" -eq 1 ]"
check_that "  following tables and keys preserved" \
  bash -c "grep -qF '[profiles.work]' '$f' && grep -qFx 'model = \"gpt\"' '$f'"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\nstatus_line = ["model-name", "git-branch"]\n' > "$f"
cp "$f" "$TMP/codex-custom-before"
sync_as "$h" > "$TMP/codex-custom-out"
check_that "custom user list → file byte-identical" cmp -s "$f" "$TMP/codex-custom-before"
check_that "custom user list → reported as not touched" grep -qF 'custom tui.status_line' "$TMP/codex-custom-out"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\nstatus_line = [\n  "model-name",\n]\n' > "$f"
cp "$f" "$TMP/codex-multiline-before"
sync_as "$h" >/dev/null
check_that "multiline array → file byte-identical (manual form, not edited)" \
  cmp -s "$f" "$TMP/codex-multiline-before"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\n%s\n' "$CODEX_NEW" > "$f"
cp "$f" "$TMP/codex-current-before"
sync_as "$h" >/dev/null
check_that "already-current list → file byte-identical" cmp -s "$f" "$TMP/codex-current-before"

h="$(new_home)"; f="$h/.codex/config.toml"
printf '[tui]\n%s\n' "$CODEX_OLD" > "$f"
sync_as "$h" >/dev/null
cp "$f" "$TMP/codex-after-1"
sync_as "$h" > "$TMP/codex-run2-out"
check_that "second run → config byte-identical" cmp -s "$f" "$TMP/codex-after-1"
check_that "second run → no codex change reported" not grep -q '^  ~ codex/' "$TMP/codex-run2-out"

# ── Copilot footer.showQuota ─────────────────────────────────────────────────
echo "▶ Copilot footer.showQuota"

h="$(new_home)"; f="$h/.copilot/settings.json"
printf '{"theme":"auto"}\n' > "$f"
sync_as "$h" >/dev/null
check_that "showQuota absent → set to true" [ "$(jq -r '.footer.showQuota' "$f")" = true ]
check_that "  other keys kept (theme)" [ "$(jq -r '.theme' "$f")" = auto ]

h="$(new_home)"; f="$h/.copilot/settings.json"
printf '{"footer":{"showQuota":false},"theme":"auto"}\n' > "$f"
sync_as "$h" >/dev/null
check_that "explicit showQuota=false → preserved" [ "$(jq -r '.footer.showQuota' "$f")" = false ]

h="$(new_home)"; f="$h/.copilot/settings.json"
printf '{"footer":{"showQuota":true,"other":1}}\n' > "$f"
sync_as "$h" >/dev/null
check_that "explicit showQuota=true with sibling keys → sibling kept" \
  [ "$(jq -r '.footer.other' "$f")" = 1 ]

h="$(new_home)"; f="$h/.copilot/settings.json"
printf '{"theme":"auto"}\n' > "$f"
sync_as "$h" >/dev/null
cp "$f" "$TMP/copilot-after-1"
sync_as "$h" > "$TMP/copilot-run2-out"
check_that "second run → settings.json byte-identical" cmp -s "$f" "$TMP/copilot-after-1"
check_that "second run → no copilot/quota change reported" not grep -q '^  ~ copilot/quota' "$TMP/copilot-run2-out"

h="$(new_home)"
sync_as "$h" >/dev/null
check_that "no settings.json → none created" [ ! -e "$h/.copilot/settings.json" ]

# ── Gemini ui.footer (quota already default: nothing written) ────────────────
echo "▶ Gemini ui.footer"

h="$(new_home)"; f="$h/.gemini/settings.json"
printf '{"theme":"x"}\n' > "$f"
sync_as "$h" >/dev/null
check_that "ui.footer.items not written (quota is in the derived default footer)" \
  [ "$(jq -r '.ui.footer.items // "absent"' "$f")" = absent ]

echo
if [ "$FAILED" -eq 0 ]; then
  echo "✓ OK: usage-limit wiring (Codex status_line, Copilot footer.showQuota, Gemini unchanged)"
else
  echo "✗ FALHOU: usage-limit wiring"; exit 1
fi
