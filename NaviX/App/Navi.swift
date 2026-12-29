import Combine
import SwiftUI
import MapKit
import BackgroundTasks

@main struct Navi: App {
    @Environment(\.scenePhase) var phase
    static let identifier = "vn.demo.navixvn.refresh"
    static func schedule(_ ok: Bool) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        let last = UserDefaults.standard.double(forKey: "checked")
        request.earliestBeginDate = ok ? Date(timeIntervalSince1970:last + 604800) : Date().addingTimeInterval(21600)
        do { try BGTaskScheduler.shared.submit(request) }
        catch { print("Không lên lịch được",error) }
    }
    var body: some Scene {
        WindowGroup {
            DriveView().task(id:phase) {
                if phase == .active {
                    let result = await Traffic.shared.refresh()
                    Self.schedule(result)
                }
            }
        }
        .backgroundTask(.appRefresh(Self.identifier)) {
            let result = await Traffic.shared.refresh()
            await Self.schedule(result)
        }
    }
}

final class GPS: NSObject, ObservableObject, CLLocationManagerDelegate {
    let manager = CLLocationManager()
    let updates = PassthroughSubject<CLLocation,Never>()
    @Published var fix: CLLocation?
    @Published var denied = false
    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        denied = [.denied,.restricted].contains(manager.authorizationStatus)
        if [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus) {
            manager.startUpdatingLocation()
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        fix = locations.last
        if let fix { updates.send(fix) }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { fix = nil }
}
extension MKPolyline {
    func distanceFrom(_ position: CLLocationCoordinate2D) -> Double {
        let p = MKMapPoint(position)
        var best = Double.infinity
        let points = self.points()
        for i in 1..<max(1,pointCount) {
            let a = points[i-1], b = points[i]
            let x = b.x-a.x, y = b.y-a.y
            let t = min(1,max(0,((p.x-a.x)*x+(p.y-a.y)*y)/max(0.000001,x*x+y*y)))
            best = min(best,p.distance(to:MKMapPoint(x:a.x+t*x,y:a.y+t*y)))
        }
        return best
    }
}

struct DriveView: View {
    @StateObject private var gps = GPS()
    @ObservedObject private var traffic = Traffic.shared
    @State private var camera: MapCameraPosition = .userLocation(fallback:.automatic)
    @State private var query = ""
    @State private var results = [MKMapItem]()
    @State private var target: MKMapItem?
    @State private var route: MKRoute?
    @State private var step = 0
    @State private var announced = -1
    @State private var showFees = false
    @State private var arrived = false
    @State private var busy = false
    @State private var note = ""
    @State private var retry = Date.distantPast
    @State private var speed = "–"
    @FocusState private var typing: Bool
    private let timer = Timer.publish(every:1,on:.main,in:.common).autoconnect()
    var turns: [MKRoute.Step] { route?.steps.filter { !$0.instructions.isEmpty && $0.polyline.pointCount > 0 } ?? [] }
    var body: some View {
        Map(position:$camera) {
            UserAnnotation()
            if let route { MapPolyline(route.polyline).stroke(.blue,lineWidth:7) }
            if let target { Marker(target.name ?? "Điểm đến",coordinate:target.placemark.coordinate) }
        }
        .mapControls { MapUserLocationButton(); MapCompass() }
        .safeAreaInset(edge:.top) {
            VStack(alignment:.leading,spacing:10) {
                if let route {
                    Text(target?.name ?? "Lộ trình").font(.caption.bold())
                    Text(turns.indices.contains(step) ? turns[step].instructions : "Theo tuyến màu xanh")
                        .font(.title3.bold())
                    Text(String(format:"Tuyến ban đầu · %.1f km · %.0f phút",route.distance/1000,route.expectedTravelTime/60)).font(.caption)
                } else {
                    HStack {
                        Image(systemName:"magnifyingglass")
                        TextField("Bạn muốn đi đâu?",text:$query).focused($typing)
                            .onSubmit { Task { await search() } }
                        Button("Tìm") { Task { await search() } }.disabled(busy)
                    }
                    ForEach(results.indices,id: \.self) { i in
                        let item = results[i]
                        Button { Task { await navigate(item) } } label: {
                            VStack(alignment:.leading) {
                                Text(item.name ?? "Địa điểm").bold()
                                Text(item.placemark.title ?? "").font(.caption).lineLimit(2)
                            }
                        }.disabled(busy)
                    }
                }
                if busy { ProgressView() }
                if gps.denied { Text("Hãy bật quyền vị trí trong Cài đặt.") }
                if !note.isEmpty { Text(note).font(.callout.bold()) }
            }.padding().frame(maxWidth:.infinity,alignment:.leading)
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:20)).padding(.horizontal)
        }
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:12) {
                if !traffic.warning.isEmpty {
                    Text(traffic.warning).bold().foregroundStyle(.yellow)
                }
                HStack {
                    VStack {
                        Text(speed).font(.system(size:42,weight:.bold,design:.rounded)).monospacedDigit()
                            .foregroundStyle(traffic.fast ? Color.orange : Color.white)
                        Text("km/h").font(.caption)
                    }
                    Text(traffic.limit == 0 ? "–" : String(traffic.limit))
                        .font(.title2.bold()).foregroundStyle(.black).frame(width:58,height:58)
                        .background(.white,in:Circle()).overlay(Circle().stroke(.red,lineWidth:5))
                    Spacer()
                    Button {showFees = true} label: { Label("Phí",systemImage:"ticket") }.buttonStyle(.bordered)
                    if route != nil {
                        Button("Kết thúc") {
                            endTrip()
                            camera = .userLocation(fallback:.automatic)
                        }.buttonStyle(.bordered).disabled(busy)
                    } else { Label("Ô tô",systemImage:"car.fill") }
                }
                Text(traffic.status + " · © OpenStreetMap\nTham khảo · Ưu tiên biển báo thực tế").font(.caption)
            }.padding().foregroundStyle(.white)
                .background(Color(red:0.03,green:0.11,blue:0.2),in:RoundedRectangle(cornerRadius:22)).padding(.horizontal)
        }
        .onAppear { gps.manager.requestWhenInUseAuthorization() }
        .sheet(isPresented:$showFees) { TollSheet(traffic:traffic) }
        .onReceive(gps.updates) { tick($0) }
        .onReceive(timer) { _ in
            if abs(gps.fix?.timestamp.timeIntervalSinceNow ?? 10) >= 5 {
                speed = "–"; traffic.clear()
            }
        }
    }
    func endTrip() {
        gps.manager.allowsBackgroundLocationUpdates = false
        gps.manager.pausesLocationUpdatesAutomatically = true
        route = nil; target = nil; note = ""; traffic.setTrip(false)
        announced = -1; arrived = false
    }
    func search() async {
        guard !busy, !query.isEmpty else { return }
        typing = false; busy = true; results = []; note = ""
        defer { busy = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let p = gps.fix { request.region = MKCoordinateRegion(center:p.coordinate,latitudinalMeters:40000,longitudinalMeters:40000) }
        do {
            let response = try await MKLocalSearch(request:request).start()
            results = Array(response.mapItems.prefix(4))
            if results.isEmpty { note = "Không tìm thấy địa điểm" }
        } catch { note = "Không tìm thấy. Kiểm tra mạng hoặc đổi từ khóa." }
    }
    func navigate(_ destination: MKMapItem) async {
        guard !busy else { return }
        guard let p = gps.fix, abs(p.timestamp.timeIntervalSinceNow)<5, (0...30).contains(p.horizontalAccuracy) else {
            note = "Chờ GPS chính xác rồi chọn lại"; return
        }
        busy = true; note = "Đang tính tuyến…"
        defer { busy = false }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark:MKPlacemark(coordinate:p.coordinate))
        request.destination = destination
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        do {
            let response = try await MKDirections(request:request).calculate()
            guard let best = response.routes.min(by:{ $0.expectedTravelTime < $1.expectedTravelTime }) else { throw URLError(.badServerResponse) }
            route = best; step = 0; target = destination; results = []; note = ""
            gps.manager.showsBackgroundLocationIndicator = true
            gps.manager.pausesLocationUpdatesAutomatically = false
            gps.manager.allowsBackgroundLocationUpdates = true
            traffic.setTrip(true)
            arrived = false; announced = -1
            traffic.guidance(turns.first?.instructions ?? "Bắt đầu dẫn đường")
            camera = .userLocation(followsHeading:true,fallback:.automatic)
        } catch { note = "Không tính được tuyến. Kiểm tra mạng và vùng hỗ trợ Apple Maps." }
    }
    func tick(_ p:CLLocation) {
        guard abs(p.timestamp.timeIntervalSinceNow)<5, (0...20).contains(p.horizontalAccuracy) else {
            speed = "–"; traffic.clear(); return
        }
        speed = p.speed < 0 ? "–" : String(Int((p.speed*3.6).rounded()))
        traffic.evaluate(p)
        guard let route, let target, !arrived, !busy else { return }
        if p.distance(from:CLLocation(latitude:target.placemark.coordinate.latitude,longitude:target.placemark.coordinate.longitude)) < 30 {
            if !arrived { gps.manager.allowsBackgroundLocationUpdates = false; traffic.guidance("Đã gần điểm đến"); arrived = true }
            note = "Đã gần điểm đến"; return
        }
        if route.polyline.distanceFrom(p.coordinate) > 60 {
            note = "Lệch tuyến · kiểm tra lại hướng đi"
            if Date().timeIntervalSince(retry)>25 {
                retry = Date()
                Task { await navigate(target) }
            }
            return
        }
        note = ""
        let list = turns
        if step+1 < list.count && list[step+1].polyline.distanceFrom(p.coordinate)<18 &&
            list[step].polyline.distanceFrom(p.coordinate)>20 {
            step += 1
            if announced != step {traffic.guidance(list[step].instructions)}
        }
        if step+1 < list.count && announced != step+1 {
            let next = list[step+1]
            let distance = MKMapPoint(p.coordinate).distance(to:next.polyline.points()[0])
            if distance < min(350,max(70,p.speed*12)) {
                announced = step+1
                traffic.guidance((distance>25 ? "Sau "+String(Int(distance))+" mét, " : "") + next.instructions)
            }
        }
    }
}
