#!/usr/bin/env bash
# audit-cli-binaries.sh — detects vendor *installer scripts* saved into a PATH bin
# directory under the command's own name (instead of being piped to bash), plus
# broken and shadowed command entries.
#
# Failure mode this catches: `curl -fsSL https://…/install.sh -o ~/.local/bin/agy`
# leaves the installer AT the binary path. The installer then finds "$BINARY_PATH"
# already present — itself — prints "already installed", and exits 0 without ever
# installing. The command is dead, and the fix it suggests (`rm <binary>`) deletes
# the installer, so nothing can be reinstalled without re-downloading it.
#
#   --probe   additionally run `<cmd> --version` and flag installer usage text
#   --dirs    override the scanned directories (colon-separated)
#
# Exit: 0 clean · 1 findings · 2 usage error.
# Read-only and idempotent: never moves, links or deletes anything. macOS + Linux.
set -uo pipefail

PROBE=false
DIRS="${PATH}"

while [ $# -gt 0 ]; do
  case "$1" in
    --probe) PROBE=true ;;
    --dirs) DIRS="${2:-}"; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

# --- helpers ---------------------------------------------------------------

# file(1) exists on macOS and in every distro the bootstrap supports; if it is
# missing we fall back to the shebang, which is enough for this check.
kind_of() {
  local path="$1" type head1
  if command -v file >/dev/null 2>&1; then
    type="$(file -b "$path" 2>/dev/null || true)"
    case "$type" in
      *Mach-O*|*ELF*|*PE32*) printf 'binary'; return ;;
      *script*|*ASCII*|*Unicode*) printf 'script'; return ;;
    esac
  fi
  head1="$(head -1 "$path" 2>/dev/null || true)"
  case "$head1" in
    '#!'*/sh*|'#!'*'/bash*|'#!'*'/zsh*|'#!'*'/dash*|'#!'*'/env*) printf 'script' ;;
    *) printf 'data' ;;
  esac
}

# Tier A — an installer that self-detects as "already installed": the deadlock,
#          the command cannot work and cannot be reinstalled.
# Tier B — vendor installer markers without that self-check: needs human eyes,
#          since legitimate launchers (pi, cursor) are scripts too.
classify_installer() {
  local body
  body="$(head -c 200000 "$1" 2>/dev/null | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  [ -n "$body" ] || return 0

  case "$body" in
    *'already installed'*)
      case "$body" in
        *'rm "'*|*delete\ the\ binary*|*'fresh\ installation'*)
          printf 'A'; return ;;
      esac ;;
  esac

  case "$body" in
    *curl\ -fssl*|*download_base_url*|*download_url=*|*install\.sh*|*agent\ installer*|*cli\ installer*)
      printf 'B'; return ;;
  esac
}

# Behavioural proof: an installer answering `--version` with usage text. Exit 0
# ONLY on a match — otherwise every script with empty version output is reported.
probe_says_installer() {
  local out
  # alarm() bounds the call; stdin is /dev/null so nothing can block on a prompt.
  out="$( (perl -e 'alarm 20; exec @ARGV' "$1" --version </dev/null 2>&1 || true) | head -5)"
  [ -n "$out" ] || return 1
  case "$out" in
    *[Ii]nstaller*|*'Usage: install.sh'*|*'Invalid version format'*|*'requires a version argument'*|*'Unknown parameter'*)
      printf '%s\n' "$out" | head -1 ;;
    *) return 1 ;;
  esac
}

# macOS/Linux system dirs shadow each other by design (coreutils in /bin vs
# /usr/bin), so they are out of scope. Homebrew and /usr/local are NOT excluded:
# that is exactly where real vendor-CLI drift shows up (e.g. a Codex Cask at
# 0.150.1 sitting next to a self-updated 0.151.0, or three node prefixes).
is_system_dir() {
  case "${1%/}" in
    /bin|/usr/bin|/sbin|/usr/sbin) return 0 ;;
  esac
  return 1
}

# --- scan ------------------------------------------------------------------

FINDINGS=0
SCANNED=0
seen_dirs=":"
names_file="$(mktemp)"

# PATH is the only input we deliberately split on ':'.
# shellcheck disable=SC2206
dirs=(${DIRS//:/ })

for dir in "${dirs[@]}"; do
  [ -n "$dir" ] || dir="."
  [ -d "$dir" ] || continue
  # PATH repeats entries (e.g. ~/.local/bin appears at two positions here);
  # scanning a dir twice would double every finding.
  case "$seen_dirs" in *":$dir:"*) continue ;; esac
  seen_dirs="$seen_dirs$dir:"
  SCANNED=$((SCANNED + 1))
  shadow_eligible=true
  if is_system_dir "$dir"; then shadow_eligible=false; fi

  for entry in "$dir"/*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    name="$(basename "$entry")"
    # Only user/vendor dirs feed the shadow report.
    if [ "$shadow_eligible" = true ]; then
      printf '%s\t%s\n' "$name" "$dir" >> "$names_file"
    fi

    # 1. broken symlink: the command name exists, its target does not.
    if [ -L "$entry" ] && [ ! -e "$entry" ]; then
      printf 'BROKEN\t%s\t-> %s\n' "$entry" "$(readlink "$entry" 2>/dev/null || echo '?')"
      FINDINGS=$((FINDINGS + 1))
      continue
    fi

    [ -f "$entry" ] || continue
    [ -L "$entry" ] && continue
    [ -x "$entry" ] || continue

    # 2. installer script sitting at the command path.
    [ "$(kind_of "$entry")" = "script" ] || continue
    tier="$(classify_installer "$entry")"
    if [ -n "$tier" ]; then
      printf 'INSTALLER-%s\t%s\n' "$tier" "$entry"
      FINDINGS=$((FINDINGS + 1))
    elif [ "$PROBE" = true ]; then
      if msg="$(probe_says_installer "$entry")"; then
        printf 'PROBE\t%s\t%s\n' "$entry" "$msg"
        FINDINGS=$((FINDINGS + 1))
      fi
    fi
  done
done

# 3. shadowed names: one command resolving from two user/vendor dirs whose
# entries are genuinely different files — a real drift risk (a CLI present in
# both its vendor bin dir and ~/.local/bin at different versions, say).
# One line per shadowed name: "name<TAB>dir1,dir2". The dir-set is the group
# key, so eight node-tooling names sharing three prefixes read as one condition
# instead of eight findings.
shadow_lines="$(mktemp)"
while IFS=$'\t' read -r count name; do
  [ "${count:-0}" -gt 1 ] || continue
  paths="$(awk -F'\t' -v n="$name" '$1==n {print $2}' "$names_file" | sort -u)"
  resolved="$(while IFS= read -r d; do
                realpath "$d/$name" 2>/dev/null || printf '%s/%s\n' "$d" "$name"
              done <<< "$paths" | sort -u)"
  # identical targets are intentional aliases, not drift
  if [ "$(printf '%s\n' "$resolved" | grep -c .)" -le 1 ]; then continue; fi
  printf '%s\t%s\n' "$name" "$(printf '%s' "$paths" | paste -sd, -)" >> "$shadow_lines"
done < <(cut -f1 "$names_file" | sort | uniq -c | awk '{print $1"\t"$2}')

# Group by dir-set: "dirset<TAB>name name name".
if [ -s "$shadow_lines" ]; then
  awk -F'\t' '{ names[$2] = names[$2] $1 " "; cnt[$2]++ }
              END { for (d in names) printf "%d\t%s\t%s\n", cnt[d], d, substr(names[d], 1, length(names[d]) - 1) }' \
    "$shadow_lines" | sort -rn | while IFS=$'\t' read -r n dirs group_names; do
      shown="$(printf '%s\n' "$group_names" | tr ' ' '\n' | grep -v '^$' | head -8 | tr '\n' ' ')"
      if [ "$n" -gt 8 ]; then
        printf 'SHADOW\t%s(+%d more)\t%s\n' "$shown" "$((n - 8))" "$(printf '%s' "$dirs" | tr ',' ' ')"
      else
        printf 'SHADOW\t%s\t%s\n' "$shown" "$(printf '%s' "$dirs" | tr ',' ' ')"
      fi
    done > "$shadow_lines.out"
  cat "$shadow_lines.out"
  # the loop above runs in a subshell (pipe), so it cannot update FINDINGS here;
  # the group count is taken from what it actually printed.
  FINDINGS=$((FINDINGS + $(grep -c '^SHADOW' "$shadow_lines.out" || true)))
  rm -f "$shadow_lines.out"
fi
rm -f "$shadow_lines"

rm -f "$names_file"

if [ "$FINDINGS" -eq 0 ]; then
  printf 'OK: no installer-in-PATH, no broken links (%d dir(s) scanned)\n' "$SCANNED"
  exit 0
fi

printf '\n%d finding(s) across %d dir(s). Remediation: ref/15-cli-install-hygiene.md\n' \
  "$FINDINGS" "$SCANNED"
exit 1
