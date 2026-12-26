#!/bin/zsh
# Builds a development copy with its own bundle ID, visible to UI automation tools
# (which skip menu-bar-only apps). Extra arguments go to xcodebuild.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
xcodegen generate -q
xcodebuild -project FrictionlessMonitor.xcodeproj -scheme FrictionlessMonitor -configuration "${CONFIG:-Debug}" PRODUCT_BUNDLE_IDENTIFIER=mstrslv.FrictionlessMonitor.dev \
  -derivedDataPath build/dd build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= "$@" > build/qa.log 2>&1 \
  || { grep -E 'error:' build/qa.log | sort -u; exit 1; }
rm -rf "build/Frictionless Dev.app"
ditto "build/dd/Build/Products/${CONFIG:-Debug}/FrictionlessMonitor.app" "build/Frictionless Dev.app"
plutil -replace LSUIElement -bool false "build/Frictionless Dev.app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "Frictionless Dev" "build/Frictionless Dev.app/Contents/Info.plist"
codesign --force --sign - --entitlements App/FrictionlessMonitor.entitlements "build/Frictionless Dev.app" 2>/dev/null
echo "built build/Frictionless Dev.app"
