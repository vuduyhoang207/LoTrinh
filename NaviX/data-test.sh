set -euo pipefail
cd NaviX
cat App/Signs.swift > /tmp/data.swift
sed -n '/^struct Site:/,/^}/p' App/Traffic.swift >> /tmp/data.swift
sed '/^struct TollSheet/,$d' App/Weekly.swift | grep -v 'import SwiftUI' >> /tmp/data.swift
cat >> /tmp/data.swift <<'SWIFT'
let local = try JSONDecoder().decode(VEC.self,from:Data(contentsOf:URL(fileURLWithPath:"App/vec.json")))
precondition(local.price(578726,578728) == 34529 && local.price(0,0) == nil && local.prices.count == 444)
let url = URL(string:"https://raw.githubusercontent.com/vuduyhoang207/NaviX-OpenData/main/roads.json")!
let (data,_) = try await URLSession.shared.data(from:url)
let roads = try Snapshot.read(data)
print("OSM",roads.points.count,roads.speeds.count/20,roads.cameras.count)
let fees = try await VEC.fetch()
print("VEC",fees.stations.count,fees.prices.count)
SWIFT
swift /tmp/data.swift
