#!/bin/bash
# Build GoldPilot on a borrowed Mac, locally (nothing goes to the cloud).
# Needs: Xcode (App Store, free) and XcodeGen (`brew install xcodegen`).
# Usage, from the ios_app folder copied onto the Mac:
#   bash tools/build_on_mac.sh            -> runs the unit tests and makes build/GoldPilot.ipa (unsigned)
#   bash tools/build_on_mac.sh --no-tests -> only the .ipa
# To install straight onto a plugged-in iPhone instead, open GoldPilot.xcodeproj in Xcode, pick your
# Apple ID under Signing & Capabilities > Team, choose the iPhone as destination and press Run.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || { echo "Install XcodeGen first: brew install xcodegen"; exit 1; }
xcodegen generate

if [[ "${1:-}" != "--no-tests" ]]; then
  SIM=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [^(]+' | sed 's/ *$//' || true)
  if [[ -n "$SIM" ]]; then
    xcodebuild test -project GoldPilot.xcodeproj -scheme GoldPilot \
      -destination "platform=iOS Simulator,name=$SIM" CODE_SIGNING_ALLOWED=NO | tail -20
  else
    echo "No iPhone simulator installed: skipping the unit tests (Xcode > Settings > Platforms adds one)."
  fi
fi

rm -rf build
xcodebuild -project GoldPilot.xcodeproj -scheme GoldPilot -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -archivePath build/GoldPilot.xcarchive archive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" | tail -5
mkdir -p build/Payload
cp -R build/GoldPilot.xcarchive/Products/Applications/GoldPilot.app build/Payload/
(cd build && zip -qry GoldPilot.ipa Payload)
echo "Done: $(pwd)/build/GoldPilot.ipa  (unsigned; copy it to the Windows PC and install with Sideloadly)"
