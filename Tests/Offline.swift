let graph = try Streets(URL(fileURLWithPath:"vn.bin"))
typealias Location = CLLocationCoordinate2D
func pt(_ y:Double,_ x:Double)->Location { Location(latitude:y,longitude:x) }
let center = pt(21.028,105.835)
precondition(!graph.search("Nguyễn Trãi",near:center).isEmpty)
precondition(graph.search("10.77,106.69",near:center).count == 1)
precondition(graph.path(center,pt(0,0),0) == nil)
let cities = [center,pt(16.065,108.22),pt(10.776,106.70),pt(12.24,109.19),pt(10.035,105.78),pt(21.0,105.74),pt(20.85,106.68),pt(16.46,107.59),pt(12.68,108.04),pt(11.94,108.44)]
for c in cities {
    for mode in 0...2 {
        var ok = false
        for row in graph.nearby(c,2) {
            guard let a = row.first(where:{ n in graph.edges(n).contains { graph.meta($0) & (8<<mode) != 0 } }) else { continue }
            for b in row.reversed().prefix(20) where graph.distance(graph.point(a),graph.point(b))>200 {
                if let path = graph.path(graph.point(a),graph.point(b),mode) {
                    precondition(path.meters>0 && !path.turns.isEmpty)
                    ok=true
                    break
                }
            }
            if ok { break }
        }
        precondition(ok,"No route for city at latitude \(c.latitude) mode \(mode)")
    }
}
let intercity = graph.path(center,pt(20.85,106.68),0)
precondition((intercity?.meters ?? 0)>70000)
print("30 city routes and Hanoi-Haiphong OK")

let testTime = TrafficClock(Date(timeIntervalSince1970:0))
precondition(testTime.active(8,420,480) && !testTime.active(8,360,420))
let traffic17 = Traffic.shared
precondition(traffic17.turns.count > 500 && !traffic17.zones.isEmpty)
for row in traffic17.turns.values.flatMap({$0}) where row[3] == 0 && testTime.active(row[5],row[6],row[7]) {
    precondition(traffic17.blocked(row[0],row[1],row[2],row[4],testTime))
}
precondition(traffic17.blocked(1403113,1403129,1403106,1,testTime))
precondition(!traffic17.blocked(1403113,1403129,1403106,4,testTime))

let choices = graph.options(center,pt(21.005,105.818),0)
precondition((2...3).contains(choices.count),"Expected distinct alternatives in Hanoi")
for (index, route) in choices.enumerated() {
    precondition(route.duration > 0 && route.coords.count == route.segments.count + 1)
    precondition(abs(route.lengths.reduce(0,+) - route.meters) < 0.1)
    for prior in choices.prefix(index) { precondition(route.overlap(with:Set(prior.segments)) < 0.88) }
    for edge in route.segments { precondition(graph.meta(edge) & 8 != 0) }
}
let reroute = graph.options(center,pt(21.005,105.818),0,alternatives:false)
precondition(reroute.count == 1 && reroute[0].segments == choices[0].segments)
print("Offline alternatives and rerouting OK",choices.count)
