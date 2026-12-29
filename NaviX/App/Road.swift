import CoreLocation
struct RoadIndex {
    init(bytes:Data) { data = bytes }
    let data:Data
    init() {
        if let url = Bundle.main.url(forResource:"speeds",withExtension:"bin"),
           let file = try? Data(contentsOf:url,options:.mappedIfSafe), file.count % 20 == 0 {
            data = file
        } else { data = Data() }
    }
    func lookup(_ p:CLLocation, scooter:Bool) -> Int {
        guard p.horizontalAccuracy <= 15, p.course >= 0, p.speed >= 2,
              p.courseAccuracy >= 0, p.courseAccuracy < 35 else { return 0 }
        let y = p.coordinate.latitude * 1e6
        let x = p.coordinate.longitude * 1e6
        let east = cos(p.coordinate.latitude * .pi/180) * 0.11132
        let angle = p.course * .pi/180
        let hx = sin(angle), hy = cos(angle)
        return data.withUnsafeBytes { (buf:UnsafeRawBufferPointer) -> Int in
            func value(_ i:Int) -> Double {
                Double(Int32(littleEndian:buf.loadUnaligned(fromByteOffset:i,as:Int32.self)))
            }
            var lo = 0, hi = buf.count/20
            while lo < hi {
                let m = (lo+hi)/2
                if value(20*m) < y-1400 { lo = m+1 } else { hi = m }
            }
            var best = 1e9, answer = 0
            var candidates = [(Double,Int)]()
            for i in stride(from:20*lo,to:buf.count,by:20) {
                let lat = value(i)
                if lat > y+1400 { break }
                let lon = value(i+4)
                if abs(lon-x)>1500 { continue }
                let ax = (lon-x)*east, ay = (lat-y)*0.11057
                let dx = (value(i+12)-lon)*east, dy = (value(i+8)-lat)*0.11057
                let length = hypot(dx,dy)
                let dot = hx*dx+hy*dy
                guard length > 0, abs(dot) > 0.87*length else { continue }
                let t = min(1,max(0,-(ax*dx+ay*dy)/(length*length)))
                let d = hypot(ax+t*dx,ay+t*dy)
                guard d <= 19 else { continue }
                let n = Int(buf[i+16+(scooter ? 2 : 0)+(dot < 0 ? 1 : 0)])
                candidates.append((d,n))
                if d < best { best = d; answer = n }
            }
            guard best <= 11, !candidates.contains(where: { $0.1 != answer && $0.0 <= best+max(4,p.horizontalAccuracy*0.6) }) else { return 0 }
            return answer
        }
    }
}
