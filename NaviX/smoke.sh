set -euo pipefail
cd NaviX
cat App/Signs.swift > /tmp/signcheck.swift
cat >> /tmp/signcheck.swift <<'SWIFT'
let s = Signs.shared
precondition(s.zones.values.reduce(0){ $0 + $1.count } == 29587)
let p = s.zones.values.flatMap{$0}.first{$0.label == "Cấm vượt"}!
let fix = CLLocation(latitude:Double(p.y)/1e6,longitude:Double(p.x)/1e6)
precondition(s.nearby(fix,0)["Cấm vượt"] == 0)
let t = TrafficClock(Date(timeIntervalSince1970:0))
precondition(t.active(8,420,421) && !t.active(8,419,420))
print("Sign index and Vietnam time OK")
SWIFT
swift /tmp/signcheck.swift
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(x["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS" in k for x in v if x["name"].startswith("iPhone")))')
xcrun simctl boot "$device"
xcodebuild -quiet -project NaviXVN.xcodeproj -target NaviXVN -configuration Debug -sdk iphonesimulator ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO CONFIGURATION_BUILD_DIR="$PWD/sim" build
cp ../App/{speeds.bin,cameras.json,Notices.txt} sim/NaviXVN.app/
codesign -fs - sim/NaviXVN.app
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" sim/NaviXVN.app
xcrun simctl privacy "$device" grant location vn.demo.navixvn
xcrun simctl location "$device" set 21.0285,105.8542
xcrun simctl launch "$device" vn.demo.navixvn
sleep 8
xcrun simctl spawn "$device" launchctl list | grep vn.demo.navixvn
xcrun simctl io "$device" screenshot screen.png
