#!/usr/bin/env bash
# Prints line coverage for both libraries from an .xcresult bundle as Markdown, grouped by source folder.
set -euo pipefail

xcrun xccov view --report --json "${1:?usage: coverage-summary.sh <result bundle>}" | jq -r '
  def pct: if .executable == 0 then "–" else "\((.covered * 1000 / .executable | round) / 10)%" end;
  def area: sub(".*/Sources/Helio(Kit|Core)/"; "") | split("/") | .[:-1][:2] | join("/") | if . == "" then "(root)" else . end;
  .targets[] | select(.name == "HelioKit" or .name == "HelioCore")
  | "### \(.name) line coverage: \({covered: .coveredLines, executable: .executableLines} | pct)",
    "",
    "| Area | Coverage | Lines |",
    "| --- | ---: | ---: |",
    (.files
      | group_by(.path | area)
      | map({
          area: (.[0].path | area),
          covered: (map(.coveredLines) | add),
          executable: (map(.executableLines) | add)
        })
      | sort_by(-.executable)
      | .[]
      | "| \(.area) | \(pct) | \(.executable) |")'
