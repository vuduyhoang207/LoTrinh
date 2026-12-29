import Foundation
import CoreLocation

final class Streets: @unchecked Sendable {
    struct FileData:Decodable { let points:[[Int]],names:[String],ways:[[Int]] }
    struct Edge { let to:Int, road:Int, mask:Int }
    struct PathData {
        let coords:[CLLocationCoordinate2D]
        let turns:[(String,Double)]
        let meters:Double
    }
    let points:[CLLocationCoordinate2D], names:[String], ways:[[Int]]
    private(set) var adj:[[Edge]]
    private(set) var grid:[Int:Set<Int>] = [:]
    private var incoming:[Int]
    static func key(_ p:CLLocationCoordinate2D)->Int { Int(p.latitude*200)*100000+Int(p.longitude*200) }
    init(_ url:URL) throws {
        let file = try JSONDecoder().decode(FileData.self,from:Data(contentsOf:url))
        points = file.points.map { .init(latitude:Double($0[0])/1e6,longitude:Double($0[1])/1e6) }
        names = file.names
        ways = file.ways
        adj = Array(repeating:[],count:points.count)
        incoming = Array(repeating:0,count:points.count)
        for (i,w) in ways.enumerated() {
            for j in 4..<w.count {
                let a = w[j]
                grid[Self.key(points[a]),default:[]].insert(i)
                if j == 4 { continue }
                let b = w[j-1]
                adj[b].append(Edge(to:a,road:i,mask:w[2]))
                adj[a].append(Edge(to:b,road:i,mask:w[3]))
                incoming[a] |= w[2]
                incoming[b] |= w[3]
            }
        }
    }
    func nearby(_ p:CLLocationCoordinate2D,_ radius:Int)->Set<Int> {
        var set = Set<Int>()
        let k = Self.key(p)
        for i in -radius...radius {
            for j in -radius...radius {
                if let ids = grid[k+i*100000+j] { set.formUnion(ids) }
            }
        }
        return set
    }
    func distance(_ a:CLLocationCoordinate2D,_ b:CLLocationCoordinate2D)->Double {
        hypot((a.latitude-b.latitude)*110700,(a.longitude-b.longitude)*104000)
    }
    func search(_ query:String, near:CLLocationCoordinate2D)->[(String,CLLocationCoordinate2D)] {
        func fold(_ s:String)->String {
            s.lowercased().folding(options:.diacriticInsensitive,locale:Locale(identifier:"vi")).replacingOccurrences(of:"đ",with:"d")
        }
        let key = fold(query)
        let matches = Set(names.indices.filter { fold(names[$0]).contains(key) })
        var found = [Int:Int]()
        for w in ways where matches.contains(w[0]) {
            let a = w[4+(w.count-4)/2]
            if let b = found[w[0]], distance(near,points[b]) <= distance(near,points[a]) { continue }
            found[w[0]] = a
        }
        return found.sorted {distance(near,points[$0.value]) < distance(near,points[$1.value])}.prefix(30).map { (names[$0.key],points[$0.value]) }
    }
    func path(_ start:CLLocationCoordinate2D,_ end:CLLocationCoordinate2D,_ mode:Int)->PathData? {
        let bit = 1 << mode
        func snap(_ p:CLLocationCoordinate2D,_ source:Bool)->Int? {
            var best = 120.0
            var result:Int?
            for i in nearby(p,1) {
                for n in ways[i].dropFirst(4) {
                    let d = distance(points[n],p)
                    if d >= best { continue }
                    let allowed = source ? adj[n].contains { $0.mask & bit != 0 } : incoming[n] & bit != 0
                    if allowed { best = d; result = n }
                }
            }
            return result
        }
        guard let a = snap(start,true), let b = snap(end,false), a != b else { return nil }
        var cost = [a:0.0], previous = [Int:(Int,Int)]()
        var heap = [(0.0,a)]
        while !heap.isEmpty {
            let u = heap[0].1
            if u == b { break }
            heap.swapAt(0,heap.count-1)
            heap.removeLast()
            var i = 0
            while i*2+1 < heap.count {
                var child = i*2+1
                if child+1 < heap.count && heap[child+1].0 < heap[child].0 { child += 1 }
                if heap[i].0 <= heap[child].0 { break }
                heap.swapAt(i,child); i = child
            }
            for edge in adj[u] where edge.mask & bit != 0 {
                let v = edge.to
                let weight = mode == 1 ? 1.0 : [1.6,1.15,1.0][ways[edge.road][1]]
                let candidate = cost[u]! + distance(points[u],points[v])*weight
                if candidate >= cost[v,default:.infinity] { continue }
                cost[v] = candidate
                previous[v] = (u,edge.road)
                heap.append((candidate+distance(points[v],points[b]),v))
                i = heap.count-1
                while i > 0 && heap[(i-1)/2].0 > heap[i].0 {
                    heap.swapAt(i,(i-1)/2); i = (i-1)/2
                }
            }
        }
        var nodes = [b], roads = [Int]()
        while let u = nodes.last, u != a {
            guard let (v,r) = previous[u] else { return nil }
            nodes.append(v); roads.append(r)
        }
        let coords = nodes.reversed().map { points[$0] }
        var turns = [(String,Double)]()
        var prev = 0.0, total = 0.0, last = ""
        for (i,r) in roads.reversed().enumerated() {
            let p = coords[i], q = coords[i+1]
            let angle = atan2((q.longitude-p.longitude)*0.934,q.latitude-p.latitude)
            let diff = atan2(sin(angle-prev),cos(angle-prev))
            let label = names[ways[r][0]]
            let meters = distance(p,q)
            total += meters
            if i == 0 || abs(diff)>0.80 || (!label.isEmpty && label != last) {
                let text = i == 0 || abs(diff)<0.55 ? "Đi tiếp" : (abs(diff)>2.65 ? "Quay đầu" : (diff>0 ? "Rẽ phải" : "Rẽ trái"))
                turns.append((text+(label.isEmpty ? "" : " · "+label),meters))
            } else { turns[turns.count-1].1 += meters }
            last = label; prev = angle
        }
        return PathData(coords:coords,turns:turns,meters:total)
    }
}
