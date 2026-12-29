import Combine
import Foundation
import CoreLocation
import AVFoundation

struct Site: Codable {
    let id: Int
    let label: String
    let lat,lon: Double
}
struct Inventory: Decodable { let elements:[Site] }
@MainActor final class Traffic: ObservableObject {
    static let shared = Traffic()
    @Published var status = "Dữ liệu đường bộ · 28/12/2026"
    @Published var warning = ""
    @Published var limit = 0
    @Published var fast = false
    private let roads = RoadIndex()
    private var sites = [Site]()
    private let cache = URL.applicationSupportDirectory.appending(path:"sites.json")
    private var busy = false
    private let voice = AVSpeechSynthesizer()
    private var spoken = [String:Date]()
    private var since: Date?
    private var previous = Date.distantPast
    private init() {
        if let url = Bundle.main.url(forResource:"cameras",withExtension:"json"),
           let data = try? Data(contentsOf:url), let inventory = try? JSONDecoder().decode(Inventory.self,from:data) {
            sites = inventory.elements
        }
        if let data = try? Data(contentsOf:cache),let list = try? JSONDecoder().decode([Site].self,from:data), !list.isEmpty {
            sites = list
            status = "Camera và trạm · " + Date(timeIntervalSince1970:UserDefaults.standard.double(forKey:"checked")).formatted(date:.numeric,time:.omitted)
        }
    }
    func refresh() async -> Bool {
        guard !busy else { return false }
        let last = UserDefaults.standard.double(forKey:"checked")
        if due(Date().timeIntervalSince1970-last) == 0 { return true }
        if Date().timeIntervalSince1970-UserDefaults.standard.double(forKey:"attempt") < 3600 { return false }
        busy = true
        UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:"attempt")
        defer { busy = false }
        do {
                var url = URLComponents(string:"https://overpass-api.de/api/interpreter")!
                url.queryItems = [URLQueryItem(name:"data",value:#"[out:json][timeout:35];area["ISO3166-1"="VN"][admin_level=2]->.vn;(node(area.vn)[highway=speed_camera];node(area.vn)[enforcement=maxspeed];node(area.vn)[barrier=toll_booth];node(area.vn)[highway=toll_gantry];);out body;"#)]
                var req = URLRequest(url:url.url!,timeoutInterval:55)
                req.setValue("NaviXVN/1.0 (github.com/vuduyhoang207/LoTrinh)",forHTTPHeaderField:"User-Agent")
                let (data,res) = try await URLSession.shared.data(for:req)
                struct Node:Decodable { let id:Int,lat,lon:Double,tags:[String:String] }
                struct Response:Decodable { let remark:String?, elements:[Node] }
                let feed = try JSONDecoder().decode(Response.self,from:data)
                guard (res as? HTTPURLResponse)?.statusCode == 200, feed.remark == nil,
                      feed.elements.count < 20000, feed.elements.contains(where:{$0.tags["highway"] == "speed_camera"}),
                      feed.elements.contains(where:{$0.tags["barrier"] == "toll_booth"}) else { throw URLError(.badServerResponse) }
            var next = sites.filter { !["Camera tốc độ","Điểm kiểm tra tốc độ","Trạm thu phí"].contains($0.label) }
            for n in feed.elements where (8...24).contains(n.lat) && (102...118).contains(n.lon) {
                let toll = n.tags["barrier"] == "toll_booth" || n.tags["highway"] == "toll_gantry"
                next.append(Site(id:n.id,label:toll ? "Trạm thu phí" : "Camera tốc độ",lat:n.lat,lon:n.lon))
            }
            try Task.checkCancellation()
            try FileManager.default.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:cache,options:.atomic)
            sites = next
            UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:"checked")
            status = "Camera và trạm · " + Date().formatted(date:.numeric,time:.omitted)
            return true
        } catch {
            status = "Chưa cập nhật · dùng bản đã lưu"
            return false
        }
    }
    func clear() {
        limit = 0
        fast = false
        since = nil
        warning = ""
        voice.stopSpeaking(at:.immediate)
    }
    func evaluate(_ p: CLLocation) {
        let now = Date()
        guard p.course >= 0, p.speed >= 0, p.horizontalAccuracy <= 20, p.horizontalAccuracy >= 0,
              abs(p.timestamp.timeIntervalSinceNow) < 5 else { clear(); warning = "Chờ GPS ổn định"; return }
        if now.timeIntervalSince(previous) > 5 { clear() }
        previous = now
        let v = p.speed*3.6
        var nearby = Signs.shared.nearby(p,0)
        let scale = 111320*cos(p.coordinate.latitude * .pi/180)
        for site in sites where abs(site.lat-p.coordinate.latitude)<0.005 {
            let dx = (site.lon-p.coordinate.longitude)*scale
            let dy = (site.lat-p.coordinate.latitude)*111320
            let d = hypot(dx,dy)
            let a = p.course * .pi/180
            guard d < min(450,max(120,p.speed*15)), dx*sin(a)+dy*cos(a)>0,
                  abs(dx*cos(a)-dy*sin(a)) < 25 else { continue }
            nearby[site.label] = min(nearby[site.label] ?? 999,Int(d))
        }
        if nearby.keys.contains(where:{$0.hasPrefix("Trạm thu phí từ")}) { nearby.removeValue(forKey:"Trạm thu phí") }
        let current = roads.lookup(p,scooter:false)
        if current != limit { since = nil; fast = false }
        limit = current
        if v > Double(limit) && limit > 0 { since = since ?? now } else { since = nil }
        fast = overspeed(v,Double(limit),now.timeIntervalSince(since ?? now),fast ? 1 : 0) != 0
        var messages = nearby.sorted { $0.value < $1.value }.map { label,d in
            (label,"\(label) · khoảng \(d) mét")
        }
        if fast { messages.insert(("speed-warning","Vượt tốc độ cho phép"),at:0) }
        warning = messages.prefix(2).map { $0.1 }.joined(separator:" • ")
        if !voice.isSpeaking, let (id,line) = messages.first(where:{ now.timeIntervalSince(spoken[$0.0] ?? .distantPast) > 60 }) {
            spoken[id] = now
            let u = AVSpeechUtterance(string:line)
            u.voice = AVSpeechSynthesisVoice(language:"vi-VN")
            voice.speak(u)
        }
    }
}
