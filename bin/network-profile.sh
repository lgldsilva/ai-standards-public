#!/usr/bin/env bash
# network-profile.sh — which internal components (setup/manifest `component`)
# this machine reaches. Off the LAN/WireGuard they are not there, and the
# standard degrades per component instead of pointing at hosts it cannot use.
#   (no args)     probes, prints "<component> reachable|unreachable" and the
#                 profile (lan: all, remote: none, partial), saves it
#   --write-env   also creates standards.env from standards.env.example when
#                 it does not exist, commenting out the variables of every
#                 unreachable component (an existing standards.env is never touched)
#   --cached      prints the last saved result without probing
# Any HTTP answer (even 401/404) counts as reachable; AIS_PROBE_TIMEOUT (3s).
set -uo pipefail
AIS_HOME="${AI_STANDARDS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
# shellcheck source=bin/manifest-lib.sh
. "$AIS_HOME/bin/manifest-lib.sh"
STATE="${AIS_NETWORK_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/ai-standards/network-profile}"
ENV_FILE="${AIS_STANDARDS_ENV:-$AIS_HOME/standards.env}"
ENV_EXAMPLE="${AIS_STANDARDS_ENV_EXAMPLE:-$AIS_HOME/standards.env.example}"

reachable() { # $1=url → 0 when anything answers
  local code
  code=$(curl -s -o /dev/null -m "${AIS_PROBE_TIMEOUT:-3}" -w '%{http_code}' "$1" 2>/dev/null) || true
  [ -n "$code" ] && [ "$code" != 000 ]
}

probe_all() { # → "<name> reachable|unreachable <vars>" lines, probed in parallel
  local tmp _k name url vars i=0
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/ais-net.XXXXXX") || return 1
  while read -r _k name url vars; do
    i=$((i + 1))
    ( if reachable "$url"; then r=reachable; else r=unreachable; fi
      printf '%s %s %s\n' "$name" "$r" "${vars:--}" >"$tmp/$(printf '%03d' "$i")" ) &
  done < <(manifest_records component)
  wait
  cat "$tmp"/* 2>/dev/null
  rm -rf "$tmp"
}

profile_of() { # stdin: probe lines → lan|remote|partial
  awk '{ n++; if ($2 == "reachable") r++ } END {
    if (n == 0 || r == n) print "lan"; else if (r == 0) print "remote"; else print "partial" }'
}

write_env() { # $1=probe lines
  [ ! -e "$ENV_FILE" ] || { echo "standards.env exists — left as is"; return 0; }
  [ -f "$ENV_EXAMPLE" ] || { echo "no standards.env.example — nothing to create"; return 0; }
  local tmp name r vars v
  tmp=$(mktemp "${ENV_FILE}.XXXXXX") || return 1
  cp "$ENV_EXAMPLE" "$tmp"
  while read -r name r vars; do
    [ "$r" = unreachable ] && [ "$vars" != - ] || continue
    for v in ${vars//,/ }; do
      sed -i.bak "s|^${v}=|# ${name} unreachable from this machine (network-profile): ${v}=|" "$tmp" && rm -f "$tmp.bak"
    done
  done <<<"$1"
  chmod 600 "$tmp" && mv "$tmp" "$ENV_FILE"
  echo "created standards.env for this network ($(profile_of <<<"$1"))"
}

main() {
  if [ "${1:-}" = --cached ]; then
    [ -f "$STATE" ] && cat "$STATE" || echo "profile: unknown (run network-profile.sh)"
    return 0
  fi
  command -v curl >/dev/null 2>&1 || { echo "network-profile: curl missing" >&2; return 1; }
  local lines prof
  lines=$(probe_all)
  prof=$(profile_of <<<"$lines")
  mkdir -p "$(dirname "$STATE")"
  { printf '%s\n' "$lines" | awk 'NF { print $1, $2 }'; echo "profile: $prof"; } | tee "$STATE"
  [ "${1:-}" != --write-env ] || write_env "$lines"
}
main "$@"
