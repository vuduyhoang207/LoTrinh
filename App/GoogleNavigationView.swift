import SwiftUI
import Security
import GoogleMaps
import GoogleNavigation
import CoreLocation

@MainActor private enum GoogleKey {
    static let query: [String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"LoTrinh.GoogleNavigation",
        kSecAttrAccount as String:"iOS"
    ]
    static var loaded: String?
    static let embedded: String? = {
        guard let url = Bundle.main.url(forResource:"LocalNavigation",withExtension:"plist"),
              let data = try? Data(contentsOf:url),
              let config = try? PropertyListDecoder().decode([String:String].self,from:data),
              let key = config["iOSKey"], !key.isEmpty else { return nil }
        return key
    }()
    static func read() -> String {
        if let embedded { return embedded }
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding:data,as:UTF8.self)
    }
    static func save(_ value:String) -> Bool {
        if value.isEmpty {
            let code = SecItemDelete(query as CFDictionary)
            return code == errSecSuccess || code == errSecItemNotFound
        }
        let data: [String:Any] = [kSecValueData as String:Data(value.utf8),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let code = SecItemUpdate(query as CFDictionary,data as CFDictionary)
        if code == errSecItemNotFound {
            return SecItemAdd(query.merging(data){ _,new in new } as CFDictionary,nil) == errSecSuccess
        }
        return code == errSecSuccess
    }
}

struct GoogleCredentials: View {
    @State private var draft = ""
    @State private var hasKey = !GoogleKey.read().isEmpty
    @State private var feedback = ""
    private func change(_ value:String) {
        guard GoogleKey.save(value) else { feedback = "Không thể cập nhật Keychain."; return }
        draft = ""
        hasKey = !value.isEmpty
        feedback = GoogleKey.loaded != nil ? "Hãy đóng hẳn và mở lại Lộ Trình để áp dụng." : hasKey ? "Đã lưu khóa trên iPhone." : "Đã xóa khóa."
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if GoogleKey.embedded != nil {
                Label("Đã tích hợp khóa iOS",systemImage:"checkmark.shield.fill").font(.headline)
                Text("Mã ứng dụng sau khi ký").font(.caption)
                Text(Bundle.main.bundleIdentifier ?? "").font(.footnote.monospaced()).textSelection(.enabled)
                if Bundle.main.bundleIdentifier != "vn.example.LoTrinh" {
                    Text("Mã này khác bản gốc. Cần cập nhật giới hạn iOS trong Google Cloud trước khi dùng Google.").font(.footnote)
                }
            } else {
            Label(hasKey ? "Đã lưu khóa iOS" : "Cần khóa Google Maps Platform",systemImage:"key.fill").font(.headline)
            Text("Bật Navigation SDK for iOS và Maps SDK for iOS trên dự án có thanh toán. Giới hạn khóa theo mã ứng dụng sau khi ký.").font(.footnote)
            Text(Bundle.main.bundleIdentifier ?? "").textSelection(.enabled).font(.system(.footnote, design:.monospaced))
            SecureField("Khóa API iOS",text:$draft).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            HStack {
                Button("Lưu khóa") { change(draft.trimmingCharacters(in:.whitespacesAndNewlines)) }
                    .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Spacer()
                if hasKey { Button("Xóa khóa",role:.destructive) { change("") } }
            }.buttonStyle(.bordered)
            if !feedback.isEmpty { Text(feedback).font(.footnote) }
            }
        }
    }
}

@MainActor private final class GoogleSession: NSObject, ObservableObject, @preconcurrency GMSNavigatorListener {
    enum Phase { case setup, loading, preview, guiding, arrived, failed }
    @Published var phase: Phase = .setup
    @Published var message = ""
    @Published var map: GMSMapView?
    @Published var summary = ""
    private var ticket = UUID()
    private var monitoring = false
    private weak var drive: Drive?
    private func fail(_ text:String) {
        message = text
        phase = .failed
    }
    func request(_ place:Place, mode:Int, drive:Drive) {
        close()
        self.drive = drive
        let key = GoogleKey.read()
        guard !key.isEmpty else { fail("Nhập và lưu khóa API trước khi tìm tuyến."); return }
        guard drive.gps.authorizationStatus == .authorizedAlways || drive.gps.authorizationStatus == .authorizedWhenInUse else {
            drive.locate()
            fail("Hãy cho phép Lộ Trình dùng vị trí chính xác rồi thử lại."); return
        }
        if let loaded = GoogleKey.loaded {
            guard loaded == key else { fail("Khóa đã thay đổi. Hãy đóng hẳn và mở lại ứng dụng."); return }
        } else {
            guard GMSServices.provideAPIKey(key) else { fail("Không khởi tạo được Google Maps."); return }
            GoogleKey.loaded = key
        }
        phase = .loading
        let id = ticket
        let terms = GMSNavigationTermsAndConditionsOptions(companyName:"Lộ Trình")
        GMSNavigationServices.showTermsAndConditionsDialogIfNeeded(with:terms) { [weak self] accepted in
            guard let self, self.ticket == id else { return }
            guard accepted else { self.fail("Chưa chấp nhận điều khoản Google Navigation."); return }
            self.preview(place,mode:mode,id:id)
        }
    }
    private func preview(_ place:Place, mode:Int, id:UUID) {
        let view = GMSMapView(options:GMSMapViewOptions())
        view.isNavigationEnabled = true
        view.travelMode = mode == 1 ? .walking : mode == 2 ? .twoWheeler : .driving
        view.routeCalloutFormat = .time
        view.shouldDisplaySpeedLimit = mode != 1
        view.shouldDisplaySpeedometer = mode != 1
        guard let nav = view.navigator,
              let end = GMSNavigationWaypoint(location:place.point,title:place.name) else {
            fail("Không thể mở bản đồ hoặc điểm đến."); return
        }
        map = view
        nav.add(self)
        nav.stopGuidanceAtArrival = true
        let options = GMSNavigationRoutingOptions(alternateRoutesStrategy:.all)
        DispatchQueue.main.asyncAfter(deadline:.now()+45) { [weak self] in
            guard let self, self.ticket == id, self.phase == .loading else { return }
            self.close()
            self.fail("Quá thời gian chờ Google. Hãy kiểm tra mạng và GPS rồi thử lại.")
        }
        nav.setDestinations([end],routingOptions:options) { [weak self] status in
            guard let self, self.ticket == id else { return }
            guard status == .OK else {
                switch status {
                case .networkError: self.fail("Mất kết nối mạng. Kiểm tra mạng hoặc quay lại dùng bản đồ ngoại tuyến.")
                case .noRouteFound: self.fail("Không tìm thấy tuyến phù hợp. Thử đổi đích hoặc phương tiện.")
                case _ where status.rawValue == 5: self.fail("Google từ chối yêu cầu. Kiểm tra trạng thái thanh toán và mã ứng dụng sau khi ký, hoặc dùng tuyến ngoại tuyến.")
                case .quotaExceeded: self.fail("Đã hết hạn mức Google Navigation.")
                case .locationUnavailable: self.fail("Chưa xác định được vị trí GPS.")
                case .travelModeUnsupported: self.fail("Google chưa hỗ trợ phương tiện này trong khu vực.")
                default: self.fail("Google không trả về tuyến (mã \(status.rawValue)). Kiểm tra khóa, mã ứng dụng, quyền SDK và thanh toán.")
                }
                return
            }
            self.phase = .preview
            self.map?.cameraMode = .overview
            self.updateSummary()
        }
    }
    func updateSummary() {
        guard let nav = map?.navigator else { return }
        let seconds = nav.timeToNextDestination, meters = nav.distanceToNextDestination
        guard seconds.isFinite,meters.isFinite,seconds >= 0,meters >= 0,seconds < 1e8,meters < 1e9 else { return }
        summary = String(format:"%.1f km  ·  %d phút",meters/1000,max(1,Int(ceil(seconds/60))))
    }
    func navigatorDidChangeRoute(_ navigator:GMSNavigator) { updateSummary() }
    func navigator(_ navigator:GMSNavigator,didArriveAt waypoint:GMSNavigationWaypoint) {
        guard phase == .guiding else { return }
        phase = .arrived
        close()
    }
    func start(mode:Int) {
        guard phase == .preview, let view = map, let nav = view.navigator, let d = drive else { return }
        if d.active { fail("Vui lòng dừng tuyến đang chạy trên xe trước."); return }
        d.pending?.cancel()
        d.busy = false
        if mode != 1 {
            d.watchRoad()
            monitoring = d.monitor
        }
        nav.voiceGuidance = d.muted ? .silent : .alertsAndGuidance
        view.roadSnappedLocationProvider?.allowsBackgroundLocationUpdates = true
        nav.isGuidanceActive = true
        view.cameraMode = .following
        phase = .guiding
        UIApplication.shared.isIdleTimerDisabled = true
    }
    func close() {
        ticket = UUID()
        if let view = map {
            if let nav = view.navigator {
                _ = nav.remove(self)
                nav.isGuidanceActive = false
                nav.clearDestinations()
            }
            view.roadSnappedLocationProvider?.allowsBackgroundLocationUpdates = false
            view.isNavigationEnabled = false
            map = nil
        }
        if monitoring { drive?.stop(); monitoring = false }
        UIApplication.shared.isIdleTimerDisabled = drive?.active == true || drive?.monitor == true
        summary = ""
    }
}

private struct GoogleCanvas: UIViewRepresentable {
    let map: GMSMapView
    func makeUIView(context:Context) -> GMSMapView { map }
    func updateUIView(_ uiView:GMSMapView,context:Context) {}
}

struct GoogleTripView: View {
    @ObservedObject var d: Drive
    let destination: Place
    let mode: Int
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = GoogleSession()
    @State private var settings = false
    var body: some View {
        VStack(spacing:0) {
            HStack {
                VStack(alignment:.leading) {
                    Text(destination.name).font(.headline).lineLimit(1)
                    Text("Google Navigation · " + GoogleRoute.modeName(mode)).font(.caption)
                }
                Spacer()
                Button(session.phase == .guiding ? "Dừng" : "Đóng") { session.close(); dismiss() }
                    .buttonStyle(.borderedProminent).tint(session.phase == .guiding ? .red : .teal)
            }.padding()
            Divider()
            switch session.phase {
            case .setup, .failed:
                ScrollView {
                    VStack(alignment:.leading,spacing:20) {
                        Label("Chọn tuyến trong Lộ Trình",systemImage:"map.fill").font(.title2.bold())
                        Text("Google sẽ nhận vị trí và điểm đến để tính tuyến. Dịch vụ cần mạng và có thể tính phí theo dự án Google Cloud.")
                        if session.phase == .failed { Text(session.message).foregroundStyle(.orange) }
                        if GoogleKey.embedded != nil {
                            GoogleCredentials()
                        } else {
                        DisclosureGroup("Thiết lập khóa Google",isExpanded:$settings) {
                            GoogleCredentials().padding(.top)
                        }
                        }
                        Button("Tìm tuyến Google") { session.request(destination,mode:mode,drive:d) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        Button("Dùng tuyến ngoại tuyến miễn phí") {
                            session.close()
                            d.offlineDestination = destination
                            d.offline = true
                            dismiss()
                        }.buttonStyle(.bordered).disabled(d.active || d.monitor)
                    }.padding()
                }
            case .loading:
                ProgressView("Đang tìm các tuyến Google…").frame(maxWidth:.infinity,maxHeight:.infinity)
            case .preview, .guiding:
                if let map = session.map { GoogleCanvas(map:map).frame(maxWidth:.infinity,maxHeight:.infinity) }
                if session.phase == .preview {
                    VStack(alignment:.leading,spacing:10) {
                        Text("Chạm đường thay thế trên bản đồ để chọn nếu có.").font(.footnote)
                        HStack {
                            Text(session.summary).bold().monospacedDigit()
                            Spacer()
                            Button("Bắt đầu") { session.start(mode:mode) }.buttonStyle(.borderedProminent).controlSize(.large)
                        }
                    }.padding()
                } else if !d.warning.isEmpty { Text(d.warning).bold().foregroundStyle(.orange).padding(8) }
            case .arrived:
                Label("Đã đến điểm đích",systemImage:"flag.checkered").font(.title2).frame(maxHeight:.infinity)
            }
        }.onAppear { settings = GoogleKey.read().isEmpty }
        .onDisappear { session.close() }
        .interactiveDismissDisabled()
    }
}
