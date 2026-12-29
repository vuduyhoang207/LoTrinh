import SwiftUI
import CoreLocation
import MapKit
import AVFoundation

struct Place: Codable, Identifiable {
    let name: String
    let address: String
    let lat, lon: Double
    var id: String { "\(lat),\(lon)" }
    var point: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    init(_ item: MKMapItem) {
        name = item.name ?? "Điểm đến"
        address = item.placemark.title ?? ""
        lat = item.placemark.coordinate.latitude
        lon = item.placemark.coordinate.longitude
    }
}

@MainActor final class Drive: NSObject, ObservableObject, CLLocationManagerDelegate {
    let gps = CLLocationManager()
    let speaker = AVSpeechSynthesizer()
    @Published var camera: MapCameraPosition = .region(.init(center: .init(latitude: 21.028, longitude: 105.84), latitudinalMeters: 14000, longitudinalMeters: 14000))
    @Published var fix: CLLocation?
    @Published var places = [Place]()
    @Published var saved = (try? JSONDecoder().decode([Place].self, from: UserDefaults.standard.data(forKey:"pins") ?? Data())) ?? []
    @Published var target: Place?
    @Published var routes = [Trip]()
    @Published var choice = 0
    @Published var mode = 0
    var walking:Bool { mode == 1 }
    let wrist = Wrist()
    @Published var warning = ""
    var lastPush = Date.distantPast
    var lastAlert = Date.distantPast
    var announced = Set<Int>()
    @Published var limit = UserDefaults.standard.integer(forKey:"limit") {
        didSet { UserDefaults.standard.set(limit,forKey:"limit") }
    }
    struct Camera: Codable, Identifiable {
        let id:Int
        let lat,lon:Double
        var point: CLLocationCoordinate2D { .init(latitude:lat,longitude:lon) }
    }
    struct DataSet:Decodable { let elements:[Camera] }
    let database: [Camera] = {
        guard let url = Bundle.main.url(forResource:"cameras",withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return [] }
        return (try? JSONDecoder().decode(DataSet.self,from:data).elements) ?? []
    }()
    @Published var own = (try? JSONDecoder().decode([Camera].self,from:UserDefaults.standard.data(forKey:"own") ?? Data())) ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(own),forKey:"own") }
    }
    var cameras:[Camera] { database + own }
    func checkSafety(_ p:CLLocation) {
        let speed = Int(max(0,p.speed)*3.6)
        var messages = [String]()
        if !walking && limit > 0 && speed > limit { messages.append("Vượt ngưỡng \(limit) km/h") }
        var nearby = Set<Int>()
        if !walking {
            for cam in cameras {
                let dist = MKMapPoint(p.coordinate).distance(to:MKMapPoint(cam.point))
                if dist < 500 { nearby.insert(cam.id) }
                guard dist < 300 else { continue }
                let dx = (cam.lon-p.coordinate.longitude)*cos(p.coordinate.latitude * .pi/180)
                let bearing = atan2(dx,cam.lat-p.coordinate.latitude)
                if p.course >= 0 && p.speed > 2 && cos(bearing-p.course * .pi/180) < 0.6 { continue }
                messages.append("Camera gần đây · \(Int(dist)) m")
                if announced.insert(cam.id).inserted { say("Chú ý camera gần đây") }
                break
            }
        }
        announced.formIntersection(nearby)
        warning = messages.joined(separator:" • ")
        if warning.hasPrefix("Vượt") && Date().timeIntervalSince(lastAlert)>25 && !speaker.isSpeaking {
            lastAlert = Date()
            say("Hãy giảm tốc độ")
        }
        if Date().timeIntervalSince(lastPush)>3 {
            lastPush = Date()
            wrist.send(instruction,"\(Int(next)) m · \(speed) km/h",warning)
        }
    }
    @Published var active = false
    @Published var busy = false
    @Published var notice = ""
    @Published var muted = false
    @Published var step = 0
    @Published var remaining = 0.0
    @Published var next = 0.0
    var pending: Task<Void,Never>?
    var lastAttempt = Date.distantPast
    var misses = 0
    var warned = false
    var route: Trip? { routes.indices.contains(choice) ? routes[choice] : nil }
    var steps: [Segment] { route?.steps ?? [] }
    var instruction: String { steps.indices.contains(step) && !steps[step].instructions.isEmpty ? steps[step].instructions : "Tiếp tục theo tuyến" }

    override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.distanceFilter = 5
    }
    func locate() {
        switch gps.authorizationStatus {
        case .notDetermined: gps.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: gps.startUpdatingLocation()
        default: notice = "Hãy bật quyền vị trí trong Cài đặt."
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.gps.authorizationStatus != .notDetermined { self.locate() }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let p = locations.last else { return }
        Task { @MainActor in self.update(p) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.notice = "Chưa nhận được GPS." }
    }
    func pin(_ p: Place) {
        if saved.contains(where: {$0.id == p.id}) { saved.removeAll {$0.id == p.id} }
        else { saved.insert(p, at: 0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey:"pins")
    }
    func search(_ text: String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        pending?.cancel()
        busy = true
        notice = ""
        places = []
        pending = Task {
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = text
            if let p = fix { req.region = .init(center:p.coordinate, latitudinalMeters:8000, longitudinalMeters:8000) }
            do {
                let result = try await MKLocalSearch(request:req).start()
                guard !Task.isCancelled else { return }
                places = result.mapItems.map(Place.init)
                if places.isEmpty { notice = "Không tìm thấy địa điểm." }
            } catch {
                guard !Task.isCancelled else { return }
                notice = "Không thể tìm kiếm. Kiểm tra mạng."
            }
            busy = false
        }
    }
    func plan(_ p: Place) {
        pending?.cancel()
        target = p
        notice = ""
        if !active { routes = []; choice = 0; camera = .automatic }
        guard let start = fix, abs(start.timestamp.timeIntervalSinceNow) < 90 else {
            busy = false
            notice = "Đang chờ GPS. Khi có vị trí, chọn Tìm tuyến."
            locate()
            return
        }
        busy = true
        lastAttempt = Date()
        pending = Task {
            let req = MKDirections.Request()
            req.source = MKMapItem(placemark: MKPlacemark(coordinate:start.coordinate))
            req.destination = MKMapItem(placemark: MKPlacemark(coordinate:p.point))
            req.transportType = walking ? .walking : .automobile
            req.requestsAlternateRoutes = !active
            do {
                let result:[Trip]
                if mode == 2 {
                    result = [try await Trip(from:start.coordinate,to:p.point)]
                } else {
                    let response = try await MKDirections(request:req).calculate()
                    result = response.routes.map(Trip.init)
                }
                guard !Task.isCancelled else { return }
                guard !result.isEmpty else { throw URLError(.resourceUnavailable) }
                routes = result
                choice = 0
                if active { begin() } else { camera = .rect(routes[0].polyline.boundingMapRect) }
            } catch {
                guard !Task.isCancelled else { return }
                notice = mode == 2 ? "Valhalla chưa tìm được tuyến xe máy. Thử lại sau." : "Không có tuyến mới. Kiểm tra mạng và vùng hỗ trợ Apple Maps."
            }
            busy = false
        }
    }
    func say(_ text: String) {
        guard !muted else { return }
        speaker.stopSpeaking(at:.immediate)
        let msg = AVSpeechUtterance(string:text)
        msg.voice = AVSpeechSynthesisVoice(language:"vi-VN")
        speaker.speak(msg)
    }
    func begin() {
        guard let route else { return }
        step = 0
        active = true
        warned = false
        misses = 0
        remaining = route.distance
        next = steps.first?.distance ?? remaining
        gps.distanceFilter = 3
        camera = .userLocation(followsHeading:true, fallback:.automatic)
        wrist.send(instruction,"\(Int(next)) m")
        say(instruction)
    }
    func stop() {
        pending?.cancel()
        speaker.stopSpeaking(at:.immediate)
        active = false
        warning = ""
        announced.removeAll()
        wrist.send("Đã dừng")
        busy = false
        gps.distanceFilter = 5
        target = nil
        routes = []
        places = []
        notice = ""
        camera = .userLocation(fallback:.automatic)
    }
    func update(_ p: CLLocation) {
        guard p.horizontalAccuracy >= 0, p.horizontalAccuracy < 65, abs(p.timestamp.timeIntervalSinceNow) < 20 else { return }
        if fix == nil { camera = .userLocation(fallback:.automatic); notice = "" }
        fix = p
        guard active, let route, let target, p.horizontalAccuracy < 35 else { return }
        defer { if active { checkSafety(p) } }
        let point = MKMapPoint(p.coordinate)
        let line = route.polyline
        let pts = line.points()
        var best = Double.infinity, progress = 0.0, total = 0.0
        guard line.pointCount > 1 else { return }
        for i in 1..<line.pointCount {
            let a = pts[i-1], b = pts[i]
            let x = b.x-a.x, y = b.y-a.y
            let t = min(1,max(0,((point.x-a.x)*x+(point.y-a.y)*y)/max(0.000001,x*x+y*y)))
            let d = point.distance(to: MKMapPoint(x:a.x+t*x,y:a.y+t*y))
            let length = a.distance(to:b)
            if d < best { best = d; progress = total + length*t }
            total += length
        }
        if best > (walking ? 45 : 75) {
            misses += 1
            if misses >= 3 && !busy && Date().timeIntervalSince(lastAttempt) > 20 {
                say("Đang tìm lại tuyến")
                plan(target)
            }
            return
        }
        misses = 0
        let traveled = progress / max(total,1) * route.distance
        remaining = max(0,route.distance-traveled)
        if remaining < 28 && point.distance(to:MKMapPoint(target.point)) < 55 {
            stop()
            notice = "Đã đến gần điểm đích."
            say(notice)
            return
        }
        var end = 0.0
        let list = steps
        for (index,s) in list.enumerated() {
            end += s.distance
            if end > traveled || index == list.count-1 {
                if index > step { step = index; warned = false; say(instruction) }
                next = max(0,end-traveled)
                if !warned && next < (walking ? 35 : 160) && next > 12 && list.indices.contains(index+1) && !list[index+1].instructions.isEmpty {
                    warned = true
                    say("Sau \(Int(next)) mét, " + list[index+1].instructions)
                }
                break
            }
        }
    }
}

import WatchConnectivity

struct Segment {
    let instructions: String
    let distance: Double
}
struct Trip {
    let name: String
    let distance, expectedTravelTime: Double
    let polyline: MKPolyline
    let steps: [Segment]
    init(_ r: MKRoute) {
        name = r.name
        distance = r.distance
        expectedTravelTime = r.expectedTravelTime
        polyline = r.polyline
        steps = r.steps.map { Segment(instructions:$0.instructions,distance:$0.distance) }
    }
    struct Reply: Decodable {
        struct Body: Decodable {
            struct Leg: Decodable {
                struct Turn: Decodable { let instruction:String; let length:Double }
                struct Summary: Decodable { let time, length:Double }
                let shape:String
                let maneuvers:[Turn]
                let summary:Summary
            }
            let legs:[Leg]
        }
        let trip:Body
    }
    init(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) async throws {
        let params:[String:Any] = ["locations":[a,b].map { ["lat":$0.latitude,"lon":$0.longitude] },
            "costing":"motor_scooter","units":"kilometers","language":"vi-VN","shape_format":"polyline6"]
        let data = try JSONSerialization.data(withJSONObject:params)
        var url = URLComponents(string:"https://valhalla1.openstreetmap.de/route")!
        url.queryItems = [.init(name:"json",value:String(decoding:data,as:UTF8.self))]
        var req = URLRequest(url:url.url!,timeoutInterval:18)
        req.setValue("LoTrinh/1.1 (github.com/vuduyhoang207/LoTrinh)",forHTTPHeaderField:"User-Agent")
        let (raw,_) = try await URLSession.shared.data(for:req)
        let reply = try JSONDecoder().decode(Reply.self,from:raw)
        guard let leg = reply.trip.legs.first else { throw URLError(.badServerResponse) }
        let bytes = Array(leg.shape.utf8)
        var cursor = 0
        func delta() throws -> Int {
            var n = 0
            for shift in stride(from:0,through:30,by:5) {
                guard cursor < bytes.count else { break }
                let v = Int(bytes[cursor])-63
                cursor += 1
                guard (0...63).contains(v) else { break }
                n |= (v & 31) << shift
                if v < 32 { return n & 1 == 1 ? ~(n >> 1) : n >> 1 }
            }
            throw URLError(.cannotDecodeContentData)
        }
        var lat = 0, lon = 0, coords = [CLLocationCoordinate2D]()
        while cursor < bytes.count {
            lat += try delta()
            lon += try delta()
            let c = CLLocationCoordinate2D(latitude:Double(lat)/1e6,longitude:Double(lon)/1e6)
            guard CLLocationCoordinate2DIsValid(c) else { throw URLError(.badServerResponse) }
            coords.append(c)
        }
        guard coords.count > 1, !leg.maneuvers.isEmpty else { throw URLError(.badServerResponse) }
        polyline = MKPolyline(coordinates:coords,count:coords.count)
        distance = leg.summary.length*1000
        expectedTravelTime = leg.summary.time
        name = "Xe máy · Valhalla · © OpenStreetMap contributors"
        steps = leg.maneuvers.map { Segment(instructions:$0.instruction,distance:$0.length*1000) }
    }
}

final class Wrist: NSObject, WCSessionDelegate {
    override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    func session(_ session:WCSession, activationDidCompleteWith state:WCSessionActivationState,error:Error?) {}
    func sessionDidBecomeInactive(_ session:WCSession) {}
    func sessionDidDeactivate(_ session:WCSession) { session.activate() }
    func send(_ text:String, _ detail:String = "", _ warning:String = "") {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled else { return }
        let msg:[String:Any] = ["text":text,"detail":detail,"warning":warning,"time":Date().timeIntervalSince1970]
        try? WCSession.default.updateApplicationContext(msg)
        if WCSession.default.isReachable { WCSession.default.sendMessage(msg,replyHandler:nil) }
    }
}
