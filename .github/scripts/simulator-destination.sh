#!/usr/bin/env bash
set -euo pipefail

if [ -n "${HELIO_SIMULATOR_ID:-}" ]; then
  echo "platform=iOS Simulator,id=$HELIO_SIMULATOR_ID"
  exit 0
fi

min_major=26
simslim_profile="$(dirname "${BASH_SOURCE[0]}")/../simslim.json"

runtimes() {
  xcrun simctl list runtimes available --json | jq -c --argjson min "$min_major" '
    [.runtimes[] | select(.platform == "iOS")
      | select((.version | split(".")[0] | tonumber) >= $min)]
    | sort_by([(if (.identifier | test("SimRuntime\\.iOS-[0-9-]+$")) then 1 else 0 end),
        (.version | split(".") | map(tonumber))]) | reverse | .[]'
}

iphone_on() {
  local runtime=$1 runtime_id udid device_type
  runtime_id=$(jq -r .identifier <<<"$runtime")
  udid=$(xcrun simctl list devices available --json | jq -r --arg rt "$runtime_id" '
    [.devices[$rt][]? | select(.name == "CI iPhone" or (.name | startswith("iPhone")))
      | select(.name | contains("Duo") | not)]
    | sort_by(.name == "CI iPhone") | first | .udid // empty')
  if [ -z "$udid" ]; then
    device_type=$(jq -r '[.supportedDeviceTypes[] | select(.productFamily == "iPhone") | select(.name | test("Duo") | not)] | last | .identifier // empty' <<<"$runtime")
    [ -z "$device_type" ] && return 0
    echo "No iPhone simulator on $runtime_id; creating one ($device_type)" >&2
    udid=$(xcrun simctl create "CI iPhone" "$device_type" "$runtime_id") || return 0
    if command -v simslim >/dev/null; then
      simslim on "$udid" --no-boot --profile "$simslim_profile" >&2 ||
        echo "simslim could not slim $udid; continuing without it" >&2
    fi
  fi
  echo "$udid $runtime_id"
}

pick() {
  local runtime found
  while IFS= read -r runtime; do
    found=$(iphone_on "$runtime")
    if [ -n "$found" ]; then
      echo "$found"
      return 0
    fi
  done < <(runtimes)
}

found=$(pick)
if [ -z "$found" ]; then
  echo "No iOS $min_major+ simulator runtime with a regular iPhone installed; downloading it" >&2
  xcodebuild -downloadPlatform iOS >&2
  found=$(pick)
fi
if [ -z "$found" ]; then
  echo "::error::No iOS $min_major+ simulator runtime with a regular iPhone available" >&2
  exit 1
fi

udid=${found%% *}
runtime_id=${found#* }
echo "Using $(xcrun simctl list devices | grep "$udid" | sed 's/^ *//') on $runtime_id" >&2
echo "platform=iOS Simulator,id=$udid"
