import CoreLocation
struct TrafficClock {
    let day:Int, minute:Int
    init(_ date:Date = Date()) {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:25200)!
        day = 1 << ((cal.component(.weekday,from:date)+5)%7)
        minute = cal.component(.hour,from:date)*60 + cal.component(.minute,from:date)
    }
    func active(_ d:Int,_ start:Int,_ end:Int)->Bool {
        day & d != 0 && minute >= start && minute < end
    }
}
final class Signs: @unchecked Sendable {
    struct Sign:Codable {
        let y,x,mask:Int
        let label:String
        let h:[Int]
    }
    struct Package:Decodable { let rules:[[Int]], points:[Sign] }
    static let shared = Signs()
    let turns:[Int:[[Int]]], zones:[Int:[Sign]]
    init(_ signs:[Sign]) { turns = [:]; zones = Dictionary(grouping:signs,by:{$0.y/5000*100000+$0.x/5000}) }
    init() {
        let url = Bundle.main.url(forResource:"traffic",withExtension:"json") ?? URL(fileURLWithPath:"App/traffic.json")
        let package = try? JSONDecoder().decode(Package.self,from:Data(contentsOf:url))
        turns = Dictionary(grouping:package?.rules ?? [],by:{$0[1]})
        zones = Dictionary(grouping:package?.points ?? [],by:{$0.y/5000*100000+$0.x/5000})
    }
    func blocked(_ a:Int,_ u:Int,_ v:Int,_ bit:Int,_ time:TrafficClock)->Bool {
        guard let rows = turns[u] else { return false }
        var only = false, allowed = false
        for r in rows where (r[0] == -1 || r[0] == a) && r[4] & bit != 0 && time.active(r[5],r[6],r[7]) {
            if r[3] == 1 { only = true; allowed = allowed || r[2] == v }
            else if r[2] == v { return true }
        }
        return only && !allowed
    }
    func nearby(_ p:CLLocation,_ mode:Int)->[String:Int] {
        var result = [String:Int]()
        let time = TrafficClock()
        let y = p.coordinate.latitude, x = p.coordinate.longitude
        let tile = Int(y*200)*100000 + Int(x*200)
        for i in -1...1 {
            for j in -1...1 {
                guard let signs = zones[tile+i*100000+j] else { continue }
                for s in signs where s.mask & (1<<mode) != 0 && time.active(s.h[0],s.h[1],s.h[2]) {
                    let dx = (Double(s.x)/1e6-x)*cos(y * .pi/180)*111000
                    let dy = (Double(s.y)/1e6-y)*111000
                    let d = hypot(dx,dy)
                    let toll = s.label.hasPrefix("Trạm")
                    guard d < (toll ? 350 : 100) else { continue }
                    if p.course >= 0 && p.speed > 2 && d > 18 && cos(atan2(dx,dy)-p.course * .pi/180) < 0.86 { continue }
                    result[s.label] = min(result[s.label] ?? 999,Int(d))
                }
            }
        }
        return result
    }
}
