#!/usr/bin/env bash
set -euo pipefail

while [ $# -gt 0 ]; do
  case "$1" in
    --source) source_file="$2" ;;
    --metadata) metadata_file="$2" ;;
    --url) url="$2" ;;
    --size) size="$2" ;;
    --notes) notes_file="$2" ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
  shift 2
done
: "${source_file:?--source is required}" "${metadata_file:?--metadata is required}"
: "${url:?--url is required}" "${size:?--size is required}" "${notes_file:?--notes is required}"

updated=$(jq --slurpfile meta "$metadata_file" --rawfile notes "$notes_file" --arg url "$url" \
  --argjson size "$size" --arg date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
  $meta[0] as $m
  | ($notes | gsub("^\\s+|\\s+$"; "")) as $notes
  | if any(.apps[]; .bundleIdentifier == $m.bundleIdentifier) then . else
      error("No app with bundle id \($m.bundleIdentifier) in the source") end
  | .apps |= map(
      if .bundleIdentifier != $m.bundleIdentifier then . else
        .appPermissions = {entitlements: $m.entitlements, privacy: $m.privacy}
        | .versions = [{
            version: $m.version,
            buildVersion: $m.buildVersion,
            date: $date,
            localizedDescription: (if $notes == "" then "Helio \($m.version)" else $notes end),
            downloadURL: $url,
            size: $size,
            minOSVersion: $m.minOSVersion
          }] + [.versions[] | select(.version != $m.version)]
      end)
' "$source_file")
printf '%s\n' "$updated" > "$source_file"
