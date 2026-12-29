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
    private var roads = RoadIndex()
    private var sites = [Site]()
    private let cache = URL.applicationSupportDirectory.appending(path:"roads12.json")
    private var busy = false
    private let voice = AVSpeechSynthesizer()
    private var spoken = [String:Date]()
    private var since: Date?
    private var previous = Date.distantPast
    private var signs = Signs.shared
    private var base = [Site]()
    private var stamp = 0
    private var entered:Station?
    private var passed = Date.distantPast
    private var trip = false
    @Published var feeStatus = "VEC · bản đi kèm ngày 29/12/2026"
    @Published var vec = (try? JSONDecoder().decode(VEC.self,from:Data(contentsOf:Bundle.main.url(forResource:"vec",withExtension:"json")!))) ?? VEC(stations:[],prices:[:])
    private let fees = URL.applicationSupportDirectory.appending(path:"vec12.json")
    private init() {
        if let url = Bundle.main.url(forResource:"cameras",withExtension:"json"),
           let data = try? Data(contentsOf:url), let inventory = try? JSONDecoder().decode(Inventory.self,from:data) {
            sites = inventory.elements
            base = sites.filter { $0.id >= 30000000000 || $0.label.contains("AI") || $0.label.contains("Quan sát") }
        }
        if let data = try? Data(contentsOf:cache), let pack = try? Snapshot.read(data) { apply(pack) }
        if let data = try? Data(contentsOf:fees),let v = try? JSONDecoder().decode(VEC.self,from:data) {
            vec = v
            feeStatus = "VEC · " + Date(timeIntervalSince1970:UserDefaults.standard.double(forKey:"fee12")).formatted(date:.numeric,time:.omitted)
        }
    }
    private func apply(_ pack:Snapshot) {
        stamp = pack.stamp
        roads = RoadIndex(bytes:pack.speeds)
        signs = Signs(pack.points)
        sites = base + pack.cameras
        status = "Đường bộ · " + Date(timeIntervalSince1970:Double(stamp)).formatted(date:.numeric,time:.omitted)
    }
    func refresh() async -> Bool {
        guard !busy else {return false}
        let prefs = UserDefaults.standard
        func pending(_ key:String)->Bool {due(Date().timeIntervalSince1970-prefs.double(forKey:key)) != 0}
        if !pending("roads12") && !pending("fee12") {return true}
        guard Date().timeIntervalSince1970-prefs.double(forKey:"try12") > 1800 else {return false}
        busy = true
        defer {busy = false}
        prefs.set(Date().timeIntervalSince1970,forKey:"try12")
        try? FileManager.default.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true)
        if pending("roads12") {
            do {
                let url = URL(string:"https://raw.githubusercontent.com/vuduyhoang207/NaviX-OpenData/main/roads.json")!
                let (data,response) = try await URLSession.shared.data(from:url)
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 60000000 else {throw URLError(.badServerResponse)}
                let pack = try await Task.detached(priority:.utility){try Snapshot.read(data)}.value
                let age = Date().timeIntervalSince1970-Double(pack.stamp)
                guard pack.stamp >= stamp, age > -86400, age < 864000 else {throw URLError(.badServerResponse)}
                try Task.checkCancellation()
                try data.write(to:cache,options:.atomic)
                apply(pack)
                prefs.set(Date().timeIntervalSince1970,forKey:"roads12")
            } catch {status = "Đường bộ · đang dùng bản đã lưu"}
        }
        if pending("fee12") {
            do {
                let next = try await VEC.fetch()
                try Task.checkCancellation()
                try JSONEncoder().encode(next).write(to:fees,options:.atomic)
                vec = next
                prefs.set(Date().timeIntervalSince1970,forKey:"fee12")
                feeStatus = "VEC · " + Date().formatted(date:.numeric,time:.omitted)
            } catch {feeStatus = "VEC · đang dùng bảng phí đã lưu"}
        }
        prefs.set(min(prefs.double(forKey:"roads12"),prefs.double(forKey:"fee12")),forKey:"checked")
        return !pending("roads12") && !pending("fee12")
    }
    func guidance(_ line:String) {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback,mode:.voicePrompt,options:[.mixWithOthers])
        try? audio.setActive(true)
        let u = AVSpeechUtterance(string:line)
        u.voice = AVSpeechSynthesisVoice(language:"vi-VN")
        voice.speak(u)
    }
    func setTrip(_ active:Bool) {
        trip = active
        if !active {
            entered = nil
            passed = .distantPast
            clear()
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        }
    }
    private func toll(_ p:CLLocation) -> String? {
        guard trip, Date().timeIntervalSince(passed)>60 else {return nil}
        let stops = vec.stations.filter{ $0.lat>0 && p.distance(from:CLLocation(latitude:$0.lat,longitude:$0.lon))<55 }
        guard stops.count == 1, let stop = stops.first, stop.id != entered?.id else {return nil}
        passed = Date()
        if let from = entered, from.road == stop.road, let amount = vec.price(from.id,stop.id) {
            entered = nil
            return "Phí dự kiến nhóm một, từ \(from.name) đến \(stop.name), \(amount) đồng"
        }
        entered = stop
        return "Gần trạm \(stop.name)"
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
        var nearby = signs.nearby(p,0)
        for label in Array(nearby.keys) where label.hasPrefix("Trạm thu phí từ") {
            nearby["Trạm thu phí"] = nearby.removeValue(forKey:label)
        }
        if let line = toll(p) { guidance(line); nearby[line] = 0; spoken[line] = now }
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
            guidance(line)
        }
    }
}
