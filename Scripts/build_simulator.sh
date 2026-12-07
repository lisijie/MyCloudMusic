#!/usr/bin/env bash
# Build the app for an iOS Simulator without code signing.
# Usage: DESTINATION='platform=iOS Simulator,name=iPhone 18 Pro' ./Scripts/build_simulator.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${DESTINATION:-generic/platform=iOS Simulator}"
xcodebuild \
  -project SynoMusic.xcodeproj \
  -scheme SynoMusic \
  -configuration Debug \
  -destination "$DESTINATION" \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build
