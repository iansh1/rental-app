#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project RentalGuide.xcodeproj -scheme RentalGuideMacPreview \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath .build/mac CODE_SIGNING_ALLOWED=NO build
open .build/mac/Build/Products/Debug/RentalGuideMacPreview.app
