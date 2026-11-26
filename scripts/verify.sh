#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plutil -lint Noesis.xcodeproj/project.pbxproj
swift test --scratch-path "${TMPDIR:-/tmp}/noesis-ipad-core"
if xcrun --find xcodebuild >/dev/null 2>&1; then
  xcodebuild -project Noesis.xcodeproj -scheme Noesis -sdk iphonesimulator -configuration Debug -derivedDataPath "${TMPDIR:-/tmp}/noesis-ipad-derived" CODE_SIGNING_ALLOWED=NO build
else
  echo 'Core tests finished. Install and select Xcode to compile the UIKit/PencilKit app.' >&2
  exit 2
fi
