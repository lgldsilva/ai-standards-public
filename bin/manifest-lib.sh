#!/usr/bin/env bash
# manifest-lib.sh — reads setup/manifest (sourced by sync-plugins.sh and
# network-profile.sh; `ai-auth setup` parses the same format).
AIS_MANIFEST="${AIS_MANIFEST:-${AIS_HOME:?AIS_HOME unset}/setup/manifest}"

# manifest_records KIND → the records of that kind, comments and blanks
# dropped, one per line with single spaces ("bundle a b c").
manifest_records() {
  [ -f "$AIS_MANIFEST" ] || return 0
  sed -e 's/#.*//' "$AIS_MANIFEST" | awk -v k="$1" '$1 == k { $1 = $1; print }'
}

# json_field FIELD < JSON array → one value of FIELD per element (jq, else python3).
json_field() {
  if command -v jq >/dev/null 2>&1; then
    jq -r --arg f "$1" '.[] | .[$f] // empty'
  elif command -v python3 >/dev/null 2>&1; then
    python3 -I -c 'import json, sys
for e in json.load(sys.stdin):
    v = e.get(sys.argv[1])
    if v is not None: print(v)' "$1"
  else
    return 1
  fi
}
