#!/bin/zsh
# Builds a debug copy and lets it test itself: menu bar clicks, panel, menus, text sizes, sleep and wake.
# Needs a logged-in desktop. Menu bar items appear and move for about 20 seconds.
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
xcodegen generate -q
xcodebuild -project FrictionlessMonitor.xcodeproj -scheme FrictionlessMonitor -configuration Debug -derivedDataPath build/dd-test PRODUCT_BUNDLE_IDENTIFIER=mstrslv.FrictionlessMonitor.dev \
  build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= > build/self-test.log 2>&1 || { grep -E 'error:' build/self-test.log | sort -u; exit 1; }
build/dd-test/Build/Products/Debug/FrictionlessMonitor.app/Contents/MacOS/FrictionlessMonitor --self-test
