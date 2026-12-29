let graph = try Streets(URL(fileURLWithPath:"App/hanoi.json"))
let center = CLLocationCoordinate2D(latitude:21.028,longitude:105.835)
precondition(!graph.search("Nguyễn Trãi",near:center).isEmpty)
precondition(graph.path(center,.init(latitude:10,longitude:106),0) == nil)
for mode in 0...2 {
    let options = graph.ways.filter { $0[2] == 7 && $0[3] == 7 && $0.count>8 }
    var tested = 0
    for w in options.prefix(300) {
        let p = graph.points[w[4]], q = graph.points[w.last!]
        if graph.distance(p,q)<100 {continue}
        guard let path = graph.path(p,q,mode) else {continue}
        precondition(path.meters>=graph.distance(p,q)-1 && !path.turns.isEmpty)
        tested += 1
        if tested == 10 {break}
    }
    precondition(tested == 10)
    print("Offline mode",mode,tested)
}
