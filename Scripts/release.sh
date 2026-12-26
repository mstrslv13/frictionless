#!/bin/zsh
# Builds what ships, into build/release:
#   FrictionlessMonitor.xcarchive   open it in Xcode, then Distribute App, for the App Store
#   Frictionless-<version>.dmg      Developer ID signed, for direct download
# Nothing is uploaded. To notarize the DMG afterwards:
#   xcrun notarytool submit build/release/Frictionless-<version>.dmg --keychain-profile <profile> --wait
#   xcrun stapler staple build/release/Frictionless-<version>.dmg
set -euo pipefail
cd "${0:A:h}/.."
out=build/release
rm -rf $out && mkdir -p $out
xcodegen generate -q
xcodebuild archive -project FrictionlessMonitor.xcodeproj -scheme FrictionlessMonitor -derivedDataPath build/dd-release \
  -archivePath $out/FrictionlessMonitor.xcarchive > $out/archive.log 2>&1 || { grep -E 'error:' $out/archive.log | sort -u; exit 1; }

app=$out/dmg/FrictionlessMonitor.app
mkdir -p $out/dmg
ditto $out/FrictionlessMonitor.xcarchive/Products/Applications/FrictionlessMonitor.app $app
version=$(plutil -extract CFBundleShortVersionString raw $app/Contents/Info.plist)
# By fingerprint, because several certificates can share a name.
identity=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
[[ -n $identity ]] || { echo "no Developer ID Application certificate, so no DMG"; exit 0; }
rm -f $app/Contents/embedded.provisionprofile
codesign --force --options runtime --timestamp --entitlements App/FrictionlessMonitor.entitlements --sign $identity $app
codesign --verify --strict --deep $app
ln -s /Applications $out/dmg/Applications
hdiutil create -quiet -volname "Frictionless Monitor" -srcfolder $out/dmg -format UDZO $out/Frictionless-$version.dmg
codesign --timestamp --sign $identity $out/Frictionless-$version.dmg
rm -rf $out/dmg
ls -lh $out
