import UserNotifications
import ActivityKit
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
    init(_ title:String,_ c:CLLocationCoordinate2D) {
        name = title
        lat = c.latitude; lon = c.longitude
        address = String(format:"Việt Nam · %.5f, %.5f",lat,lon)
    }
    init(_ item: MKMapItem) {
        name = item.name ?? "Điểm đến"
        address = item.placemark.title ?? ""
        lat = item.placemark.coordinate.latitude
        lon = item.placemark.coordinate.longitude
    }
}

@MainActor final class Drive: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Drive()
    @Published var monitor = false
    @Published var staleGPS = false
    private var expiry: Task<Void,Never>?
    private func armExpiry() {
        expiry?.cancel()
        staleGPS = false
        let delay = min(20,max(0,20+(fix?.timestamp.timeIntervalSinceNow ?? -20)))
        expiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds:UInt64(delay*1e9))
            guard !Task.isCancelled, let self, self.monitor || self.active else { return }
            self.staleGPS = true
            self.clearLimit()
            self.warning = ""
            self.refreshLive()
        }
    }
    @Published var streets:Streets?
    @Published var offline = true
    @Published var notificationInfo = "Đang kiểm tra quyền…"
    @Published var lastAlertResult = UserDefaults.standard.string(forKey:"lastAlertResult") ?? ""
    @Published var mirror = UserDefaults.standard.bool(forKey:"mirror") {
        didSet {
            UserDefaults.standard.set(mirror,forKey:"mirror")
            if mirror {
                Task { await checkAlerts(request:true) }
            } else {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["demo"])
            }
        }
    }
    private func record(_ text:String) {
        lastAlertResult = Date().formatted(date:.omitted,time:.standard) + " · " + text
        UserDefaults.standard.set(lastAlertResult,forKey:"lastAlertResult")
    }
    func checkAlerts(request:Bool = false) async {
        let center = UNUserNotificationCenter.current()
        if request {
            do { _ = try await center.requestAuthorization(options:[.alert,.sound]) }
            catch { record(error.localizedDescription) }
        }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else {
            switch settings.authorizationStatus {
            case .notDetermined: notificationInfo = "Bật thông báo trước khi rẽ để xin quyền."
            case .denied: notificationInfo = "iOS đang chặn thông báo. Mở Cài đặt và bật Cho phép thông báo."
            default: notificationInfo = "Chưa có quyền thông báo đầy đủ. Kiểm tra Cài đặt."
            }
            return
        }
        var info = ["iPhone đã cấp quyền"]
        if settings.lockScreenSetting != .enabled { info.append("Màn hình khóa đang tắt") }
        if settings.notificationCenterSetting != .enabled { info.append("Trung tâm thông báo đang tắt") }
        if settings.soundSetting != .enabled { info.append("Âm thanh đang tắt") }
        if settings.scheduledDeliverySetting == .enabled { info.append("Đang dùng tóm tắt theo lịch") }
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        if pending.contains(where:{$0.identifier == "demo"}) {
            info.append("Đang chờ gửi thử")
        } else if delivered.contains(where:{$0.request.identifier == "demo"}) {
            info.append("Có thông báo thử trong Trung tâm thông báo")
        }
        notificationInfo = info.joined(separator:" • ")
    }
    private var rules = AlertRules()
    private var alerts = [String]()
    var inBackground = false { didSet { adjustGPS() } }
    func adjustGPS() {
        guard active else { return }
        let meters = AlertRules.filter(background:inBackground,walking:walking,next:min(next,remaining),speed:fix?.speed ?? 0)
        if gps.distanceFilter != meters { gps.distanceFilter = meters }
    }
    func notifyTurn(_ message:String, test:Bool = false, heading:String = "Lộ Trình", arrival:Bool = false) {
        guard mirror else { return }
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = test ? "Lộ Trình · Thử phản chiếu" : heading
        content.body = message
        content.threadIdentifier = "guidance"
        content.sound = test || !muted ? .default : nil
        content.interruptionLevel = .active
        let id = test ? "demo" : "turn-" + UUID().uuidString
        let trigger = test ? UNTimeIntervalNotificationTrigger(timeInterval:15,repeats:false) : nil
        let req = UNNotificationRequest(identifier:id,content:content,trigger:trigger)
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized, mirror else {
                record("Chưa gửi. Kiểm tra quyền thông báo.")
                await checkAlerts()
                return
            }
            if test { center.removeDeliveredNotifications(withIdentifiers:["demo"]) }
            else if !active && !arrival { return }
            else { clearTurns(); previousTurnID = id }
            do {
                try await center.add(req)
                record(test ? "Đã hẹn sau 15 giây. Khóa iPhone ngay." : "iOS đã nhận yêu cầu thông báo.")
            } catch { record("Lỗi gửi · " + error.localizedDescription) }
            if test { await checkAlerts() }
        }
    }
    private var previousTurnID:String?
    private func clearTurns() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["turn",previousTurnID ?? "turn"])
        previousTurnID = nil
    }
    var offlineDestination: Place?
    func loadOffline() {
        let destination = offlineDestination
        offlineDestination = nil
        stop()
        guard offline else { return }
        if streets != nil {
            if let destination { plan(destination) }
            return
        }
        busy = true
        pending = Task {
            let result = await Task.detached { () -> Streets? in
                guard let url = Bundle.main.url(forResource:"vn",withExtension:"bin") else { return nil }
                return try? Streets(url)
            }.value
            guard !Task.isCancelled else { return }
            streets = result
            busy = false
            if result == nil { offline = false; notice = "Không mở được bản đồ." }
            else if let destination { plan(destination) }
        }
    }
    let gps = CLLocationManager()
    private var live:Activity<TripActivity>?
    private var refreshed = Date.distantPast
    private var liveTurn = ""
    private func refreshLive(start:Bool = false) {
        guard active else { return }
        let turn = staleGPS ? "Đang chờ vị trí mới" : misses > 0 ? "Đang kiểm tra lại tuyến" : instruction
        guard start || turn != liveTurn || Date().timeIntervalSince(refreshed) >= (inBackground && next > 550 ? 12 : 5) else { return }
        refreshed = Date()
        liveTurn = turn
        func dist(_ d:Double) -> String { d < 1000 ? "\(Int(d)) m" : String(format:"%.1f km",d/1000) }
        let state = TripActivity.ContentState(turn:turn,next:misses > 0 ? "—" : dist(next),left:dist(remaining),alert:warning)
        let content = ActivityContent(state:state,staleDate:Date().addingTimeInterval(60))
        if let live {
            Task { await live.update(content) }
        } else if start && ActivityAuthorizationInfo().areActivitiesEnabled {
            do { live = try Activity.request(attributes:TripActivity(),content:content,pushType:nil) }
            catch { notice = "Không thể hiện chỉ dẫn trên màn hình khóa." }
        }
    }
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
    @Published var warning = ""
    let roads = RoadIndex()
    @Published var roadLimit = 0
    private var pendingLimit = 0
    private var spokenLimit = 0
    private var lastLimitVoice = Date.distantPast
    func clearLimit() {
        pendingLimit = 0
        roadLimit = 0
    }

    var lastAlert = Date.distantPast

    @Published var limit = UserDefaults.standard.integer(forKey:"limit") {
        didSet { UserDefaults.standard.set(limit,forKey:"limit") }
    }
    struct Camera: Codable, Identifiable {
        let id:Int
        let label:String?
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
    @Published var observations = UserDefaults.standard.bool(forKey:"observations") {
        didSet { UserDefaults.standard.set(observations,forKey:"observations") }
    }
    @Published var weekly = UserDefaults.standard.object(forKey:"weekly") as? Bool ?? true {
        didSet { UserDefaults.standard.set(weekly,forKey:"weekly") }
    }
    @Published var updating = false
    @Published var refreshMessage = ""
    @Published var trafficUpdated = UserDefaults.standard.object(forKey:"updated17") as? Date
    @Published var extra = (try? JSONDecoder().decode([Camera].self,from:UserDefaults.standard.data(forKey:"extra17") ?? Data())) ?? []
    private var recentSigns = [String:Date]()
    private var attempted = Date.distantPast
    func refreshTraffic(_ manual:Bool = false) {
        guard !offline, !updating, manual || (weekly && Date().timeIntervalSince(trafficUpdated ?? .distantPast) >= 604800 && Date().timeIntervalSince(attempted)>3600) else { return }
        attempted = Date()
        updating = true
        Task {
            defer { updating = false }
            do {
                var url = URLComponents(string:"https://overpass-api.de/api/interpreter")!
                url.queryItems = [URLQueryItem(name:"data",value:#"[out:json][timeout:35];area["ISO3166-1"="VN"][admin_level=2]->.vn;(node(area.vn)[highway=speed_camera];node(area.vn)[enforcement=maxspeed];node(area.vn)[barrier=toll_booth];node(area.vn)[highway=toll_gantry];);out body;"#)]
                var req = URLRequest(url:url.url!,timeoutInterval:55)
                req.setValue("LoTrinh/2.0 (github.com/vuduyhoang207/LoTrinh)",forHTTPHeaderField:"User-Agent")
                let (data,res) = try await URLSession.shared.data(for:req)
                struct Node:Decodable { let id:Int,lat,lon:Double,tags:[String:String] }
                struct Response:Decodable { let remark:String?, elements:[Node] }
                let feed = try JSONDecoder().decode(Response.self,from:data)
                guard (res as? HTTPURLResponse)?.statusCode == 200, feed.remark == nil,
                      feed.elements.count < 20000, feed.elements.contains(where:{$0.tags["highway"] == "speed_camera"}),
                      feed.elements.contains(where:{$0.tags["barrier"] == "toll_booth"}) else { throw URLError(.badServerResponse) }
                var added = [Camera]()
                for node in feed.elements where (8...24).contains(node.lat) && (102...118).contains(node.lon) {
                    let toll = node.tags["barrier"] == "toll_booth" || node.tags["highway"] == "toll_gantry"
                    if !toll && database.contains(where:{$0.id == node.id || abs($0.lat-node.lat)<0.0002 && abs($0.lon-node.lon)<0.0002 && $0.label == "Camera tốc độ"}) { continue }
                    added.append(Camera(id:-node.id,label:toll ? "Trạm thu phí" : "Camera tốc độ",lat:node.lat,lon:node.lon))
                }
                UserDefaults.standard.set(try JSONEncoder().encode(added),forKey:"extra17")
                extra = added
                trafficUpdated = Date()
                UserDefaults.standard.set(trafficUpdated,forKey:"updated17")
                refreshMessage = "Đã cập nhật camera tốc độ và trạm thu phí."
            } catch { refreshMessage = "Không thể cập nhật. Vẫn dùng dữ liệu đã lưu." }
        }
    }
    var cameras:[Camera] { (observations ? database : database.filter { $0.label != "Quan sát giao thông" }) + own + extra.filter { $0.label != "Trạm thu phí" } }
    func checkSafety(_ p:CLLocation) {
        let speed = Int(max(0,p.speed)*3.6)
        var messages = [String]()
        let candidate = walking ? 0 : roads.lookup(p,scooter:mode == 2)
        roadLimit = pendingLimit == candidate ? candidate : 0
        pendingLimit = candidate
        let personal = limit > 0 && (roadLimit == 0 || limit < roadLimit)
        let threshold = personal ? limit : roadLimit
        if !walking && mirror && rules.speed(speed,threshold:threshold,now:Date()) {
            let source = personal ? "cá nhân" : "bản đồ"
            alerts.append("⚠️ Giảm tốc · \(speed) km/h · Mức \(source) \(threshold) km/h")
        }
        if !walking && threshold > 0 && speed > threshold {
            let title = personal ? "Vượt ngưỡng cá nhân" : "Vượt mức trên bản đồ"
            messages.append("\(title) \(threshold) km/h")
        }

        if !walking {
            let point = MKMapPoint(p.coordinate)
            var nearby = Set<Int>()
            var nearest: (Camera,Double)?
            for cam in cameras where abs(cam.lat-p.coordinate.latitude)<0.007 && abs(cam.lon-p.coordinate.longitude)<0.007 {
                let dist = point.distance(to:MKMapPoint(cam.point))
                if dist < 650 { nearby.insert(cam.id) }
                guard dist <= 500 else { continue }
                let dx = (cam.lon-p.coordinate.longitude)*cos(p.coordinate.latitude * .pi/180)
                let bearing = atan2(dx,cam.lat-p.coordinate.latitude)
                if p.course >= 0 && p.speed > 2 && cos(bearing-p.course * .pi/180) < 0.6 { continue }
                if dist < (nearest?.1 ?? .infinity) { nearest = (cam,dist) }
            }
            rules.cameras.formIntersection(nearby)
            if let (cam,dist) = nearest {
                let title = cam.label ?? "Camera đã lưu"
                let line = "\(title) · \(Int(dist)) m"
                messages.append(line)
                if rules.camera(cam.id,meters:dist) {
                    alerts.append("📷 " + line)
                    say("Chú ý, " + title + " cách khoảng \(Int(dist)) mét")
                }
            }
        }
        if !walking {
            var signs = Traffic.shared.nearby(p,mode)
            for booth in extra where booth.label == "Trạm thu phí" && abs(booth.lat-p.coordinate.latitude)<0.004 && abs(booth.lon-p.coordinate.longitude)<0.004 {
                let distance = p.distance(from:CLLocation(latitude:booth.lat,longitude:booth.lon))
                if distance < 250 { signs["Trạm thu phí"] = min(Int(distance),signs["Trạm thu phí"] ?? 999) }
            }
            if signs.keys.contains(where:{$0.hasPrefix("Trạm thu phí từ")}) { signs.removeValue(forKey:"Trạm thu phí") }
            for (name,meters) in signs.sorted(by:{$0.value<$1.value}).prefix(3) {
                let line = "Gần khu vực · " + name + " · \(meters) m"
                messages.append(line)
                let key = name.hasPrefix("Trạm") ? "Trạm" : name
                if Date().timeIntervalSince(recentSigns[key] ?? .distantPast)>90 {
                    recentSigns[key] = Date()
                    if alerts.isEmpty && !speaker.isSpeaking && !warning.hasPrefix("Vượt") { say("Chú ý gần khu vực " + name) }
                    alerts.append(line)
                }
            }
        }
        warning = messages.joined(separator:" • ")
        if warning.hasPrefix("Vượt") && Date().timeIntervalSince(lastAlert)>25 && !speaker.isSpeaking {
            lastAlert = Date()
            let label = personal ? "ngưỡng cá nhân" : "giới hạn theo bản đồ"
            say("Bạn đang vượt " + label + " \(threshold) ki lô mét một giờ. Hãy giảm tốc độ.")
        } else if messages.isEmpty && roadLimit > 0 && !speaker.isSpeaking &&
                    spokenLimit != roadLimit && Date().timeIntervalSince(lastLimitVoice)>12 {
            spokenLimit = roadLimit
            lastLimitVoice = Date()
            say("Giới hạn theo bản đồ, \(roadLimit) ki lô mét một giờ.")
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
        for old in Activity<TripActivity>.activities { Task { await old.end(nil,dismissalPolicy:.immediate) } }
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
        if let c = GoogleRoute.coordinate(text) {
            pending?.cancel()
            places = [Place("Điểm tọa độ",.init(latitude:c.0,longitude:c.1))]
            busy = false
            notice = ""
            return
        }
        if offline {
            guard let streets,!text.isEmpty else { return }
            let origin = fix?.coordinate ?? CLLocationCoordinate2D(latitude:21.025,longitude:105.81)
            pending?.cancel()
            busy = true
            pending = Task {
                let matches = await Task.detached { streets.search(text,near:origin) }.value
                guard !Task.isCancelled else { return }
                places = matches.map { Place($0.0,$0.1) }
                busy = false
                notice = places.isEmpty ? "Thử tên đường hoặc chạm vào bản đồ." : ""
            }
            return
        }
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
                if offline {
                    guard let streets else { throw URLError(.resourceUnavailable) }
                    let vehicle = mode
                    let alternatives = !active
                    let worker = Task.detached { streets.options(start.coordinate,p.point,vehicle,alternatives:alternatives) }
                    let paths = await withTaskCancellationHandler(operation:{ await worker.value },onCancel:{worker.cancel()})
                    guard !Task.isCancelled else { return }
                    result = paths.map { Trip($0,vehicle) }
                } else if mode == 2 {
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
                notice = offline ? "Chưa tìm được đường. Chọn điểm gần đường trong dữ liệu Việt Nam." : mode == 2 ? "Valhalla chưa tìm được tuyến xe máy. Thử lại sau." : "Không có tuyến mới. Kiểm tra mạng và vùng hỗ trợ Apple Maps."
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
    func watchRoad() {
        guard !busy, !active else { return }
        locate()
        guard gps.authorizationStatus == .authorizedAlways || gps.authorizationStatus == .authorizedWhenInUse else { return }
        if walking { mode = 0 }
        monitor = true
        armExpiry()
        gps.activityType = .automotiveNavigation
        gps.showsBackgroundLocationIndicator = true
        gps.allowsBackgroundLocationUpdates = true
        gps.pausesLocationUpdatesAutomatically = false
        gps.startUpdatingLocation()
        camera = .userLocation(followsHeading:true, fallback:.automatic)
    }
    func begin() {
        guard let route else { return }
        step = 0
        gps.activityType = walking ? .fitness : .automotiveNavigation
        gps.pausesLocationUpdatesAutomatically = false
        gps.showsBackgroundLocationIndicator = true
        gps.allowsBackgroundLocationUpdates = true
        gps.startUpdatingLocation()
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback,mode:.voicePrompt,options:[.mixWithOthers])
        try? audio.setActive(true)
        speaker.usesApplicationAudioSession = true
        rules.lastStep = -1
        rules.lastBand = 501
        active = true
        armExpiry()
        warned = false
        misses = 0
        remaining = route.distance
        next = steps.first?.distance ?? remaining
        adjustGPS()
        camera = .userLocation(followsHeading:true, fallback:.automatic)
        refreshLive(start:true)
        say(instruction)
    }
    func stop() {
        pending?.cancel()
        speaker.stopSpeaking(at:.immediate)
        active = false
        monitor = false
        expiry?.cancel()
        staleGPS = false
        lastAlert = .distantPast
        gps.allowsBackgroundLocationUpdates = false
        gps.pausesLocationUpdatesAutomatically = true
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        if let current = live { live = nil; Task { await current.end(nil,dismissalPolicy:.immediate) } }
        clearLimit()
        spokenLimit = 0
        warning = ""
        recentSigns.removeAll()
        rules = AlertRules()
        alerts.removeAll()
        clearTurns()
        busy = false
        gps.distanceFilter = 5
        target = nil
        routes = []
        places = []
        notice = ""
        camera = .userLocation(fallback:.automatic)
    }
    func update(_ p: CLLocation) {
        if p.horizontalAccuracy < 0 || p.horizontalAccuracy >= 35 { clearLimit(); warning = "" }
        guard p.horizontalAccuracy >= 0, p.horizontalAccuracy < 65, abs(p.timestamp.timeIntervalSinceNow) < 20 else { return }
        if fix == nil { camera = .userLocation(fallback:.automatic); notice = "" }
        fix = p
        if active || monitor { armExpiry() }
        if monitor && !active && p.horizontalAccuracy < 35 {
            alerts.removeAll(keepingCapacity:true)
            checkSafety(p)
            if !alerts.isEmpty { notifyTurn(alerts.joined(separator:" • "),heading:"Cảnh báo") }
        }
        guard active, let route, let target, p.horizontalAccuracy < 35 else { return }

        let point = MKMapPoint(p.coordinate)
        defer { if active { refreshLive() } }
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
        alerts.removeAll(keepingCapacity:true)
        checkSafety(p)
        if best > (walking ? 45 : 75) {
            if !alerts.isEmpty { notifyTurn(alerts.joined(separator:" • "),heading:"Cảnh báo") }
            misses += 1
            if misses >= 3 && !busy && Date().timeIntervalSince(lastAttempt) > 20 {
                say("Đang tìm lại tuyến")
                plan(target)
            }
            return
        }
        misses = 0
        defer {
            if active {
                adjustGPS()
                if !alerts.isEmpty { notifyTurn(alerts.joined(separator:"\n"),heading:"Lộ Trình · Dẫn đường") }
            }
        }

        let traveled = progress / max(total,1) * route.distance
        remaining = max(0,route.distance-traveled)
        if AlertRules.arrived(remaining,point.distance(to:MKMapPoint(target.point))) {
            stop()
            notifyTurn(target.name,heading:"🏁 Đã đến gần điểm đích",arrival:true)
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
                if best <= 25 && index == step && list.indices.contains(index+1) {
                    let action = list[index+1].instructions
                    if !action.isEmpty && list[index+1].distance > 0 && rules.turn(step:index,meters:next) {
                        let range = next < 12 ? "Ngay phía trước" : "Sau \(Int(next)) m"
                        alerts.insert(AlertRules.icon(action)+" "+range+" · "+action,at:0)
                    }
                    if !warned && next < (walking ? 35 : 160) && next > 0 && !action.isEmpty {
                        warned = true
                        say("Sau \(Int(next)) mét, " + action)
                    }
                }
                break
            }
        }
    }
}


// Alert rules shared with macOS regression tests.
struct AlertRules {
    var lastStep = -1
    var lastBand = 501
    var speeding = false
    var lastSpeed = Date.distantPast
    var cameras = Set<Int>()
    mutating func turn(step:Int, meters:Double) -> Bool {
        guard step >= lastStep, meters > 0, meters <= 500 else { return false }
        if step > lastStep { lastStep = step; lastBand = 501 }
        let band = meters <= 50 ? 50 : meters <= 200 ? 200 : 500
        guard band < lastBand else { return false }
        lastBand = band
        return true
    }
    mutating func speed(_ value:Int, threshold:Int, now:Date) -> Bool {
        guard threshold > 0 else { return false }
        if value <= threshold-2 { speeding = false }
        guard value > threshold, !speeding, now.timeIntervalSince(lastSpeed) >= 30 else { return false }
        speeding = true
        lastSpeed = now
        return true
    }
    mutating func camera(_ id:Int, meters:Double) -> Bool {
        meters <= 500 && cameras.insert(id).inserted
    }
    static func arrived(_ left:Double,_ direct:Double)->Bool { left < 28 && direct < 55 }
    static func icon(_ text:String)->String {
        let s = text.lowercased()
        if s.contains("quay đầu") || s.contains("u-turn") { return "↩️" }
        if s.contains("vòng xuyến") || s.contains("roundabout") || s.contains("vòng xoay") { return "🔄" }
        if s.contains("trái") || s.contains("left") { return "⬅️" }
        if s.contains("phải") || s.contains("right") { return "➡️" }
        return "⬆️"
    }
    static func filter(background:Bool,walking:Bool,next:Double,speed:Double)->Double {
        guard background else { return 3 }
        if walking { return next > 80 ? 7 : 3 }
        if next <= 80 { return 3 }
        return next > 550 && speed > 8 ? 18 : 8
    }
}
// End alert rules

struct Segment {
    let instructions: String
    let distance: Double
}
struct Trip {
    let name: String
    let distance, expectedTravelTime: Double
    let polyline: MKPolyline
    let steps: [Segment]
    init(_ path:Streets.PathData,_ mode:Int) {
        name = path.via.isEmpty ? "Ngoại tuyến · Thời gian ước tính" : "Qua " + path.via
        distance = path.meters
        expectedTravelTime = path.duration
        polyline = MKPolyline(coordinates:path.coords,count:path.coords.count)
        steps = path.turns.map { Segment(instructions:$0.0,distance:$0.1) }
    }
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
                struct Turn: Decodable { let instruction:String; let length:Double; let street_names:[String]? }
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
        req.setValue("LoTrinh/2.0 (github.com/vuduyhoang207/LoTrinh)",forHTTPHeaderField:"User-Agent")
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
        steps = leg.maneuvers.map { turn in
            var text = turn.instruction
            if let street = turn.street_names?.first, !street.isEmpty, !text.localizedCaseInsensitiveContains(street) {
                text += " · " + street
            }
            return Segment(instructions:text,distance:turn.length*1000)
        }
    }
}

// Sorted by starting latitude. Each record spans at most 1,202 microdegrees.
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
