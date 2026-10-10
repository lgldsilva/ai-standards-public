#!/usr/bin/env bash
# Provider de teste (só tests/): usa DUMMY_API_KEY e AI_USAGE_HTTP.
provider_kind() { echo windows; }
provider_fetch() {
  local key; key=$(usage_cred_env DUMMY_API_KEY)
  [ -n "$key" ] || return 3
  printf 'Authorization: Bearer %s\n' "$key" | usage_http "https://dummy.test/usage"
}
