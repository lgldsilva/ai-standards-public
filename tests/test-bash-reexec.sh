#!/usr/bin/env bash
# test-bash-reexec.sh — macOS system bash 3.2 re-execs into Homebrew bash.
#
# Non-interactive PATH on the Mac is /usr/bin:/bin, so the shebang starts
# bash 3.2 and `local -A` fails. The preamble must exec Homebrew bash
# (Apple Silicon or Intel prefix) before that line runs. Linux bash is
# already >= 4, so the same preamble stays put.
set -uo pipefail
export AIS_SYNC_PLUGINS=0  # never touch the real claude plugins from a fake HOME
AIS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$AIS_HOME/bin/sync-agents.sh"
fail() { echo "✗ FALHOU: $1"; exit 1; }

# The re-exec has to be parsed and run before any bash-4-only statement.
reexec_line="$(grep -n 'exec "$_ais_bash"' "$SCRIPT" | head -1 | cut -d: -f1)"
assoc_line="$(grep -n 'local -A ' "$SCRIPT" | head -1 | cut -d: -f1)"
[ -n "$reexec_line" ] || fail "preamble de reexec ausente"
[ -n "$assoc_line" ] || fail "local -A ausente"
[ "$reexec_line" -lt "$assoc_line" ] || fail "reexec (linha $reexec_line) precisa vir antes de local -A (linha $assoc_line)"

eval "$(sed -n '/^ais_pick_newer_bash()/,/^}/p' "$SCRIPT")"

FAKE="$(mktemp -d "${TMPDIR:-/tmp}/ais-test.XXXXXX")"
trap 'rm -rf "$FAKE"' EXIT
mkdir -p "$FAKE/bin"
cat > "$FAKE/bin/bash" << 'EOF'
#!/bin/sh
printf 'reexeced\n'
exit 0
EOF
chmod +x "$FAKE/bin/bash"

pick="$(AIS_BASH_CANDIDATES="$FAKE/bin/bash" ais_pick_newer_bash)" \
  || fail "candidato executável não foi escolhido"
[ "$pick" = "$FAKE/bin/bash" ] || fail "escolheu '$pick'"

if AIS_BASH_CANDIDATES="$FAKE/bin/missing" ais_pick_newer_bash >/dev/null 2>&1; then
  fail "candidato ausente deveria falhar"
fi

# Same guard as the script, with the major version passed in so the test
# does not depend on this machine's bash.
run_guard() {
  local major="$1" candidate="$2" already="${3:-}"
  AI_STANDARDS_BASH_REEXEC="$already" AIS_BASH_CANDIDATES="$candidate" \
    bash -c '
      ais_pick_newer_bash() {
        local c
        for c in ${AIS_BASH_CANDIDATES:-/opt/homebrew/bin/bash /usr/local/bin/bash}; do
          if [ -x "$c" ]; then printf "%s\n" "$c"; return 0; fi
        done
        return 1
      }
      major="$1"
      if [ -z "${AI_STANDARDS_BASH_REEXEC:-}" ] && [ "$major" -lt 4 ]; then
        _ais_bash="$(ais_pick_newer_bash)" || true
        if [ -n "${_ais_bash:-}" ]; then
          export AI_STANDARDS_BASH_REEXEC=1
          exec "$_ais_bash" -- reexec-ok
        fi
      fi
      printf "stayed\n"
    ' bash "$major"
}

out="$(run_guard 3 "$FAKE/bin/bash")"
[ "$out" = "reexeced" ] || fail "bash 3 com Homebrew deveria reexecutar (saiu: $out)"

out="$(run_guard 5 "$FAKE/bin/bash")"
[ "$out" = "stayed" ] || fail "bash 5 deveria ficar (saiu: $out)"

out="$(run_guard 3 "$FAKE/bin/missing")"
[ "$out" = "stayed" ] || fail "sem Homebrew deveria ficar no bash 3 (saiu: $out)"

out="$(run_guard 3 "$FAKE/bin/bash" 1)"
[ "$out" = "stayed" ] || fail "reexec já feito não pode repetir (saiu: $out)"

echo "✓ OK: bash < 4 reexecuta o Homebrew; bash >= 4 fica"
