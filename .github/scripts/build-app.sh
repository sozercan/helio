#!/usr/bin/env bash
set -euo pipefail

products="$RUNNER_TEMP/build-$1"
xcodebuild \
  -project App/Helio.xcodeproj \
  -scheme Helio \
  -destination "$2" \
  -derivedDataPath "$products" \
  -clonedSourcePackagesDirPath .spm \
  -disableAutomaticPackageResolution \
  -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO \
  build

.github/scripts/check-no-coverage.sh "$products"/Build/Products/Debug-*/Helio.app
