set -euo pipefail
cd NaviX
cc -Wall -Werror test.c App/Rules.c -o /tmp/check && /tmp/check
cat App/Road.swift ../Tests/RoadIndex.swift > /tmp/check.swift
swift /tmp/check.swift
xcodegen generate
xcodebuild -quiet -project NaviXVN.xcodeproj -target NaviXVN -configuration Release -sdk iphoneos ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$PWD/out" build
app=Payload/NaviXVN.app
ditto out/NaviXVN.app "$app"
cp ../App/{speeds.bin,cameras.json,Notices.txt} "$app/"
plutil -lint "$app/Info.plist"
test "$(plutil -extract MinimumOSVersion raw "$app/Info.plist")" = 17.0
xcrun lipo "$app/NaviXVN" -verify_arch arm64
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
zip -qry NaviX.ipa Payload
unzip -tq NaviX.ipa
shasum -a 256 NaviX.ipa
