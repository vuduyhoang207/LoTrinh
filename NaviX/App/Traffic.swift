import Combine
import Foundation
import CoreLocation
import AVFoundation

enum Kind: String, Codable {
    case speed, camera, closed, stop, park, pass, toll
}
struct Rule: Codable {
    let id: String
    let kind: Kind
    let lat, lon, bearing, length: Double
    let value: Int
    var label: String {
        switch kind {
        case .speed: return "Giới hạn \(value) km/h"
        case .camera: return "Camera phạt nguội"
        case .closed: return "Đường cấm"
        case .stop: return "Cấm dừng và đỗ"
        case .park: return "Cấm đỗ"
        case .pass: return "Cấm vượt"
        case .toll: return "Phí qua trạm \(value) đồng"
        }
    }
}
struct Feed: Codable {
    let version: Int
    let expires: Date
    let rules: [Rule]
    static func parse(_ data: Data) throws -> Feed {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let f = try decoder.decode(Self.self, from: data)
        guard f.version > 0, f.expires > Date(), !f.rules.isEmpty,
              f.rules.count <= 100000, Set(f.rules.map(\.id)).count == f.rules.count,
              f.rules.allSatisfy({ r in
                  !r.id.isEmpty && (-90...90).contains(r.lat) && (-180...180).contains(r.lon)
                  && (0..<360).contains(r.bearing) && (0...1000).contains(r.length)
                  && (r.kind != .speed || (5...130).contains(r.value) && r.length > 0)
                  && (r.kind != .toll || r.value >= 0)
              }) else { throw URLError(.cannotParseResponse) }
        return f
    }
}
@MainActor final class Traffic: ObservableObject {
    static let shared = Traffic()
    @Published var status = "Chưa có dữ liệu"
    @Published var warning = ""
    @Published var limit = 0
    @Published var fast = false
    private let cache = URL.applicationSupportDirectory.appending(path: "traffic.json")
    private var feed: Feed?
    private var busy = false
    private let voice = AVSpeechSynthesizer()
    private var spoken = [String:Date]()
    private var since: Date?
    private var previous = Date.distantPast
    private init() {
        if let data = try? Data(contentsOf: cache), let f = try? Feed.parse(data) {
            feed = f
            status = "Dữ liệu v\(f.version)"
        }
    }
    func refresh() async -> Bool {
        guard !busy else { return false }
        let last = UserDefaults.standard.double(forKey: "checked")
        if let feed, feed.expires > Date(), due(Date().timeIntervalSince1970-last) == 0 { return true }
        guard let path = Bundle.main.object(forInfoDictionaryKey: "TrafficURL") as? String,
              let url = URL(string:path), url.scheme == "https" else {
            status = "Chưa cấu hình nguồn giao thông"
            return false
        }
        busy = true
        defer { busy = false }
        do {
            let (data,response) = try await URLSession.shared.data(from:url)
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  response.url?.scheme == "https", data.count <= 25000000 else { throw URLError(.badServerResponse) }
            let next = try Feed.parse(data)
            guard next.version >= (feed?.version ?? 0) else { throw URLError(.badServerResponse) }
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories:true)
            try data.write(to:cache, options:.atomic)
            feed = next
            UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:"checked")
            status = "Dữ liệu v\(next.version)"
            return true
        } catch {
            status = (feed?.expires ?? .distantPast) > Date() ? "Lỗi cập nhật · dùng bản đã lưu" : "Không có dữ liệu còn hạn"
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
        guard let feed else { clear(); return }
        guard feed.expires > now else { clear(); status = "Dữ liệu hết hạn"; return }
        guard p.course >= 0, p.speed >= 0, p.horizontalAccuracy <= 20, p.horizontalAccuracy >= 0,
              abs(p.timestamp.timeIntervalSinceNow) < 5 else { clear(); warning = "Chờ GPS ổn định"; return }
        if now.timeIntervalSince(previous) > 5 { clear() }
        previous = now
        let v = p.speed*3.6
        let scale = 111320*cos(p.coordinate.latitude * .pi/180)
        var hits = [(Rule,Double)]()
        var limits = Set<Int>()
        for r in feed.rules {
            let d = ahead((r.lon-p.coordinate.longitude)*scale,(r.lat-p.coordinate.latitude)*111320,
                          p.course,r.bearing,r.length,p.horizontalAccuracy,v)
            if d < 0 { continue }
            if r.kind == .speed && d == 0 { limits.insert(r.value) }
            else { hits.append((r,d)) }
        }
        let current = limits.count == 1 ? limits.first! : 0
        if current != limit { since = nil; fast = false }
        limit = current
        if v > Double(limit) && limit > 0 { since = since ?? now } else { since = nil }
        fast = overspeed(v,Double(limit),now.timeIntervalSince(since ?? now),fast ? 1 : 0) != 0
        var messages = hits.sorted { $0.1 < $1.1 }.map { r,d in
            (r.id,r.label + (d >= 1 ? " sau \(Int(d)) mét" : ""))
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
