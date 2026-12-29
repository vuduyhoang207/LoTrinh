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
    @Published var routes = [MKRoute]()
    @Published var choice = 0
    @Published var walking = false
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
    var route: MKRoute? { routes.indices.contains(choice) ? routes[choice] : nil }
    var steps: [MKRoute.Step] { route?.steps ?? [] }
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
                let response = try await MKDirections(request:req).calculate()
                guard !Task.isCancelled else { return }
                guard !response.routes.isEmpty else { throw URLError(.resourceUnavailable) }
                routes = response.routes
                choice = 0
                if active { begin() } else { camera = .rect(routes[0].polyline.boundingMapRect) }
            } catch {
                guard !Task.isCancelled else { return }
                notice = "Không có tuyến mới. Kiểm tra mạng và vùng hỗ trợ Apple Maps."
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
        say(instruction)
    }
    func stop() {
        pending?.cancel()
        speaker.stopSpeaking(at:.immediate)
        active = false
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
