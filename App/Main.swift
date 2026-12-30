import SwiftUI
import UniformTypeIdentifiers
import MapKit
import AVFoundation

@main struct LoTrinhApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

struct Dashboard: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var d = Drive.shared
    @State private var query = ""
    @State private var importing = false
    @State private var report = ""
    @State private var settings = false
    @State private var details = false
    @AppStorage("dark") private var dark = false
    @FocusState private var focus: Bool
    private let ocean = Color(red:0.01, green:0.39, blue:0.38)
    func distance(_ m: Double) -> String {
        m >= 1000 ? String(format:"%.1f km",m/1000) : "\(Int(m)) m"
    }
    func find(_ q: String) {
        focus = false
        query = q
        d.search(q)
    }
    var body: some View {
        Group {
        if d.offline, let streets = d.streets {
            StreetCanvas(d:d,streets:streets)
        } else if d.offline {
            ProgressView("Đang mở bản đồ Việt Nam…")
        } else {
        Map(position:$d.camera) {
            UserAnnotation()
            ForEach(d.cameras) { cam in
                Marker(cam.label ?? "Camera đã lưu",systemImage:"camera.fill",coordinate:cam.point).tint(.red)
            }
            if let p = d.target { Marker(p.name,coordinate:p.point).tint(.orange) }
            if let r = d.route {
                MapPolyline(r.polyline).stroke(.white,lineWidth:10)
                MapPolyline(r.polyline).stroke(ocean,lineWidth:6)
            }
        }
        .mapStyle(.standard(elevation:.realistic,showsTraffic:true))
        .mapControls { MapCompass(); MapScaleView() }
        }
        }
        .safeAreaInset(edge:.top) {
            HStack {
                if d.active || d.monitor {
                    VStack(alignment:.leading) {
                        Text(d.monitor ? "Cảnh báo hành trình" : d.instruction).font(.headline)
                        Text(d.monitor ? "Không đặt điểm đến" : "Còn \(distance(d.next)) trong chặng").font(.caption)
                    }
                    Spacer()
                    Button { d.muted.toggle(); if d.muted { d.speaker.stopSpeaking(at:.immediate) } else if !d.monitor { d.say(d.instruction) } } label: {
                        Image(systemName:d.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                } else {
                    Image(systemName:"location.north.circle.fill").foregroundStyle(.mint)
                    Button(d.offline ? "Việt Nam · Offline" : "Lộ Trình 2.0") { d.offline.toggle() }.font(.headline).foregroundStyle(.white)
                    Spacer()
                    Button { settings = true } label: { Image(systemName:"slider.horizontal.3") }
                    Button { dark.toggle() } label: { Image(systemName:dark ? "sun.max" : "moon") }
                }
                Button {
                    d.locate()
                    d.camera = .userLocation(followsHeading:d.active,fallback:.automatic)
                } label: { Image(systemName:"location.fill") }
            }.font(.title2).padding().foregroundStyle(.white)
                .background(Color(red:0.04,green:0.15,blue:0.21),in:RoundedRectangle(cornerRadius:22)).padding(.horizontal)
        }
        .safeAreaInset(edge:.bottom) {
            VStack(alignment:.leading,spacing:12) {
                if d.staleGPS { Label("Đang chờ vị trí mới",systemImage:"location.slash").foregroundStyle(.orange) }
                if d.busy { ProgressView().frame(maxWidth:.infinity) }
                if !d.notice.isEmpty { Text(d.notice).font(.footnote).foregroundStyle(.secondary) }
                if (d.active || d.monitor) && !d.walking {
                    HStack {
                        if d.roadLimit > 0 {
                            Text("\(d.roadLimit)").bold().foregroundStyle(.black).frame(width:44,height:44).background(.white,in:Circle()).overlay(Circle().stroke(.red,lineWidth:4))
                            Text("km/h · Theo bản đồ").font(.subheadline)
                        } else { Text("Chưa xác định giới hạn").font(.subheadline) }
                        Spacer()
                        if d.limit > 0 { Text("Cá nhân · \(d.limit)").font(.caption) }
                    }
                }
                if !d.warning.isEmpty { Text(d.warning).bold().foregroundStyle(.red) }
                if d.monitor { monitorPanel }
                else if d.active { guidance }
                else if let p = d.target { options(p) }
                else { searchPanel }
            }.padding().frame(maxWidth:.infinity).background(.regularMaterial,in:RoundedRectangle(cornerRadius:24)).padding(10)
        }
        .onChange(of:d.offline) { _,_ in query = ""; d.loadOffline() }
        .sheet(isPresented:$settings) {
            NavigationStack {
                Form {
                    Section("Bản đồ Việt Nam") {
                        Toggle("Dùng ngoại tuyến",isOn:$d.offline)
                        Text("Dữ liệu OSM Việt Nam, không cần mạng. Nhập vĩ độ,kinh độ để đến điểm ở xa. Tìm tên đường hoặc chạm bản đồ. Tuyến thử nghiệm chưa xét đủ biển cấm rẽ và hạn chế theo giờ.")
                    }
                    Section("Cảnh báo khi dẫn đường") {
                        Stepper(d.limit == 0 ? "Ngưỡng cá nhân · Tắt" : "Ngưỡng \(d.limit) km/h",value:$d.limit,in:0...130,step:5)
                        Text("GPS tự tra giới hạn OSM khi xe đang chạy. Nếu đặt thêm ngưỡng cá nhân, ứng dụng cảnh báo theo mức thấp hơn. Luôn tuân thủ biển báo thực tế.").font(.caption)
                    }
                    Section("Camera · bán kính 500 m") {
                        Toggle("Thêm camera quan sát TP.HCM và Đà Nẵng",isOn:$d.observations)
                        Text("Nút giao AI là vị trí ước tính, không phải tọa độ từng thiết bị.").font(.caption)
                        Link("Danh sách Công an Hà Nội qua Dân trí",destination:URL(string:"https://dantri.com.vn/thoi-su/chi-tiet-danh-sach-vi-tri-lap-dat-gan-4300-camera-ai-o-ha-noi-20260401235825954.htm")!)
                        Link("Điểm phạt nguội Hải Phòng · Dân trí",destination:URL(string:"https://dantri.com.vn/thoi-su/phat-hien-223-truong-hop-vi-pham-sau-3-tuan-lap-camera-phat-nguoi-20230608212812784.htm")!)
                        Text("Camera quan sát · tranlong5252 (MIT)").font(.caption)
                        Text("\(d.database.count) điểm trên bản đồ Việt Nam gồm camera tốc độ và giám sát giao thông. Không phải mọi camera đều xử phạt. Dữ liệu cộng đồng có thể thiếu, sai chiều hoặc thuộc đường bên cạnh.")
                        Link("© OpenStreetMap contributors · ODbL",destination:URL(string:"https://www.openstreetmap.org/copyright")!)
                        Button("Lưu camera tại vị trí hiện tại") {
                            if let c = d.fix?.coordinate { d.own.append(.init(id:-Int(Date().timeIntervalSince1970*1000),label:nil,lat:c.latitude,lon:c.longitude)) }
                        }.disabled(d.fix == nil)
                        Button("Nhập CSV · lat,lon") { importing = true }
                            .fileImporter(isPresented:$importing,allowedContentTypes:[.commaSeparatedText,.plainText]) { result in
                                do {
                                    let url = try result.get()
                                    let access = url.startAccessingSecurityScopedResource()
                                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                                    let lines = try String(contentsOf:url,encoding:.utf8).split(whereSeparator:{ $0.isNewline })
                                    var added = [Drive.Camera]()
                                    var known = Set(d.cameras.map { "\($0.lat),\($0.lon)" })
                                    for line in lines {
                                        let row = line.split(separator:",").map { $0.trimmingCharacters(in:.whitespaces) }
                                        guard row.count == 2, let y = Double(row[0]), let x = Double(row[1]), (8...24).contains(y), (102...110).contains(x), known.insert("\(y),\(x)").inserted else { continue }
                                        added.append(.init(id:-Int.random(in:1...Int.max),label:"Camera đã nhập",lat:y,lon:x))
                                        if added.count >= 1000 { break }
                                    }
                                    d.own += added
                                    report = "Đã thêm \(added.count) điểm. Tối đa 1.000 mỗi lần."
                                } catch { report = "Không đọc được tệp CSV." }
                            }
                        Text(report).font(.caption)
                        ForEach(d.own) { c in Text("\(c.lat), \(c.lon)") }.onDelete { d.own.remove(atOffsets:$0) }
                    }
                    Section("Biển báo và phí đường bộ") {
                        Text("Tuyến ngoại tuyến xét một số lệnh cấm rẽ và giờ cấm tại lúc tính tuyến theo giờ Việt Nam. Cảnh báo gần đường cấm, cấm vượt, dừng đỗ và trạm có thể thuộc chiều hoặc đường bên cạnh. Kiểm tra biển thực tế.")
                        Text("Phí tham khảo tùy xe khi có giá. Bốn đoạn Mai Sơn – QL45, QL45 – Nghi Sơn, Nghi Sơn – Diễn Châu và Vĩnh Hảo – Phan Thiết áp dụng khoảng 900–3.600 đồng/km theo công bố tháng 3/2026.")
                        Link("Nguồn mức phí · Dân trí",destination:URL(string:"https://dantri.com.vn/thoi-su/thu-phi-cao-toc-o-thanh-hoa-he-thong-bo-tay-khi-xe-chay-qua-nhanh-20260303142010317.htm")!)
                    }
                    Section("Dữ liệu giao thông") {
                        Toggle("Tự cập nhật mỗi tuần",isOn:$d.weekly)
                        Text("Khi mở ứng dụng sau 7 ngày, tải camera tốc độ và trạm thu phí toàn quốc từ OpenStreetMap qua Overpass. Không gửi vị trí. Biển báo và mạng đường đi kèm phiên bản ứng dụng.").font(.caption)
                        if let date = d.trafficUpdated { Text("Cập nhật " + date.formatted()) }
                        Button(d.offline ? "Đang ngoại tuyến" : d.updating ? "Đang tải…" : "Cập nhật ngay") { d.refreshTraffic(true) }.disabled(d.updating || d.offline)
                        if !d.refreshMessage.isEmpty { Text(d.refreshMessage) }
                    }
                    Section("Màn hình khóa") {
                        Text("Bấm Bắt đầu trước khi khóa máy. Bật Hoạt động trực tiếp trong Cài đặt để xem chỉ dẫn. Vị trí được cập nhật khi đang dẫn đường. Nhấn Dừng để kết thúc.")
                    }
                    Section("Apple Watch") {
                        Toggle("Phản chiếu chỉ dẫn và cảnh báo",isOn:$d.mirror)
                        Text("Mốc rẽ 500, 200 và 50 m · Vượt tốc độ · Camera trong 500 m · Đến đích").font(.footnote)
                        Text(d.notificationInfo).font(.footnote).task { await d.checkAlerts() }
                            .onChange(of:phase) { _,v in if v == .active { Task { await d.checkAlerts() } } }
                        Button("Mở cài đặt thông báo iPhone") {
                            if let url = URL(string:UIApplication.openNotificationSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        Button("Gửi thử sau 15 giây") {
                            d.notifyTurn("Chỉ dẫn thử · Rẽ phải sau 100 mét.",test:true)
                        }.disabled(!d.mirror)
                        if !d.lastAlertResult.isEmpty { Text(d.lastAlertResult).font(.footnote.bold()) }
                        Button("Kiểm tra lại") { Task { await d.checkAlerts() } }
                        Text("Đeo và mở khóa Watch, bật phản chiếu Lộ Trình trong Watch → Thông báo rồi khóa iPhone. iOS chọn thiết bị hiển thị. Ứng dụng không xác nhận được Watch đã nhận.").font(.caption)
                    }
                    Section("Lộ Trình 2.0 · iPhone") {
                        Text("Bản thử chỉ dùng phản chiếu thông báo của iOS. Không kèm ứng dụng watchOS.")
                    }
                }.navigationTitle("Cảnh báo").toolbar { Button("Xong") { settings = false } }
            }
        }
        .sheet(isPresented:$details) {
            NavigationStack {
                List(Array(d.steps.enumerated()),id: \.offset) { pair in
                    VStack(alignment:.leading) {
                        Text(pair.element.instructions)
                        Text(distance(pair.element.distance)).foregroundStyle(.secondary)
                    }
                }.navigationTitle("Các chặng").toolbar { Button("Xong") { details = false } }
            }
        }
        .tint(dark ? .mint : ocean)
        .preferredColorScheme(dark ? .dark : .light)
        .onAppear { d.locate(); if d.offline && d.streets == nil && !d.busy { d.loadOffline() }; d.refreshTraffic() }
        .onChange(of:phase) { _,newPhase in d.inBackground = newPhase == .background; if newPhase == .active { d.refreshTraffic() } }
        .onChange(of:d.active || d.monitor) { _, value in UIApplication.shared.isIdleTimerDisabled = value }
    }
    var searchPanel: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"magnifyingglass")
                TextField(d.offline ? "Tên đường hoặc vĩ độ,kinh độ" : "Bạn muốn đi đâu?",text:$query).focused($focus).submitLabel(.search).onSubmit { find(query) }
                if !query.isEmpty {
                    Button { query = ""; d.stop() } label: { Image(systemName:"xmark.circle.fill") }
                }
                Button("Tìm") { find(query) }.bold()
            }.padding(12).background(.background,in:Capsule())
            HStack {
                Button { focus = false; d.watchRoad() } label: {
                    Label("Chỉ cảnh báo",systemImage:"bell.badge.fill")
                }.disabled(d.busy)
                Spacer()
                Button { d.offline.toggle() } label: {
                    Label(d.offline ? "Trực tuyến" : "Ngoại tuyến",systemImage:d.offline ? "network" : "map.fill")
                }
            }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
            if d.offline { Text("Chạm bản đồ để chọn đích · Việt Nam").font(.caption) } else { ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(["Trạm xăng","Trạm sạc","Cà phê","Bãi đỗ xe","ATM","Bệnh viện","Nhà thuốc"],id: \.self) { q in
                        Button(q) { find(q) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                }
            }
            }
            let items = query.isEmpty ? d.saved : d.places
            if !items.isEmpty {
                Text(query.isEmpty ? "ĐÃ LƯU" : "ĐỊA ĐIỂM").font(.caption.bold()).foregroundStyle(.secondary)
                ScrollView {
                    ForEach(Array(items.enumerated()),id: \.offset) { entry in
                        let p = entry.element
                        HStack {
                            Button {
                                focus = false
                                d.plan(p)
                            } label: {
                                VStack(alignment:.leading) {
                                    Text(p.name).bold()
                                    Text(p.address).font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                            Button { d.pin(p) } label: {
                                Image(systemName:d.saved.contains(where:{$0.id == p.id}) ? "star.fill" : "star").padding(8)
                            }
                        }
                        Divider()
                    }
                }.frame(maxHeight:165)
            }
        }
    }
    func options(_ p: Place) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(p.name).font(.headline)
                Spacer()
                ShareLink(item:URL(string:"https://maps.apple.com/?ll="+p.id)!)
                Button("Đóng") { query = ""; d.stop() }
            }
            Picker("Phương tiện",selection:$d.mode) {
                Text("Ô tô").tag(0)
                Text("Xe máy").tag(2)
                Text("Đi bộ").tag(1)
            }.pickerStyle(.segmented).onChange(of:d.mode) { _,_ in d.plan(p) }
            HStack {
                if d.offline {
                    Label("Ngoại tuyến · Không cần API",systemImage:"map.fill").font(.caption.bold())
                } else {
                    Button {
                        d.offlineDestination = p
                        d.offline = true
                    } label: { Label("Tính tuyến ngoại tuyến",systemImage:"map.fill") }
                }
                Spacer()
                Button { d.pin(p) } label: {
                    Image(systemName:d.saved.contains(where:{$0.id == p.id}) ? "star.fill" : "star")
                }.accessibilityLabel("Lưu hoặc bỏ lưu điểm đến")
            }.buttonStyle(.bordered)
            if d.mode == 2 && !d.offline { Text("Gửi vị trí và đích tới Valhalla (OSM). Kiểm tra biển cấm xe máy trước khi đi.").font(.caption) }
            if let r = d.route {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(d.routes.indices,id: \.self) { i in
                            let item = d.routes[i]
                            Button {
                                d.choice = i
                                d.camera = .rect(item.polyline.boundingMapRect)
                            } label: {
                                VStack(alignment:.leading,spacing:4) {
                                    HStack {
                                        Image(systemName:i == d.choice ? "checkmark.circle.fill" : "circle")
                                        Text(i == 0 ? "Đề xuất" : "Tuyến \(i+1)")
                                    }.font(.caption.bold())
                                    Text("\(max(1,Int(ceil(item.expectedTravelTime/60)))) phút · \(distance(item.distance))")
                                        .font(.subheadline.bold()).monospacedDigit()
                                }.padding(10).foregroundStyle(i == d.choice ? Color.white : Color.primary)
                                    .background(i == d.choice ? ocean : Color.secondary.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                            }.buttonStyle(.plain).accessibilityAddTraits(i == d.choice ? .isSelected : [])
                        }
                    }
                }
                Text(r.name).font(.caption).lineLimit(1)
                if d.offline { Text("Ước tính không xét ùn tắc. Tuân thủ biển báo thực tế.").font(.caption2).foregroundStyle(.secondary) }
                HStack {
                    Button("Các chặng") { details = true }
                    Spacer()
                    Button("Bắt đầu") { d.begin() }.buttonStyle(.borderedProminent)
                }
            } else if !d.busy { Button("Tìm tuyến") { d.plan(p) }.buttonStyle(.borderedProminent) }
        }
    }
    private var monitorPanel: some View {
        HStack {
            VStack(alignment:.leading) {
                Text(speedText).font(.largeTitle.bold()).monospacedDigit()
                Text("GPS · " + (d.mode == 2 ? "Xe máy" : "Ô tô")).font(.caption)
            }
            Spacer()
            Button(d.mode == 2 ? "Đổi sang ô tô" : "Đổi sang xe máy") {
                d.mode = d.mode == 2 ? 0 : 2
                d.clearLimit()
                d.warning = ""
            }.font(.caption).buttonStyle(.bordered)
            Button("Dừng",role:.destructive) { d.stop() }.buttonStyle(.borderedProminent)
        }
    }
    private var speedText: String {
        guard !d.staleGPS, let f = d.fix, f.speed >= 0, f.horizontalAccuracy < 35, abs(f.timestamp.timeIntervalSinceNow) < 20 else { return "— km/h" }
        return "\(Int(f.speed*3.6)) km/h"
    }
    var guidance: some View {
        HStack {
            VStack(alignment:.leading) {
                Text(distance(d.remaining)).font(.title.bold())
                if let r = d.route, r.distance > 0, !d.staleGPS {
                    let eta = Date().addingTimeInterval(r.expectedTravelTime * d.remaining / r.distance)
                    Text("Dự kiến " + eta.formatted(date:.omitted,time:.shortened)).font(.caption)
                }
                Text(speedText).monospacedDigit()
            }
            Spacer()
            Button("Các chặng") { details = true }
            Button("Dừng",role:.destructive) { query = ""; d.stop() }.buttonStyle(.borderedProminent)
        }
    }
}

struct StreetCanvas:View {
    @ObservedObject var d:Drive
    let streets:Streets
    @State private var center:CLLocationCoordinate2D?
    @State private var scale = 2.0
    @State private var showAll = true
    @GestureState private var offset:CGSize = .zero
    var body:some View {
        let focus = center ?? d.fix?.coordinate ?? .init(latitude:21.025,longitude:105.81)
        let origin = CLLocationCoordinate2D(latitude:focus.latitude+offset.height*scale/110700,longitude:focus.longitude-offset.width*scale/104000)
        GeometryReader { geo in
            if showAll && !d.active && !d.monitor && d.route != nil {
                RouteOverview(d:d) { showAll = false; center = d.fix?.coordinate }
            } else {
            Canvas { context,size in
                func xy(_ c:CLLocationCoordinate2D)->CGPoint {
                    CGPoint(x:size.width/2+(c.longitude-origin.longitude)*104000/scale,y:size.height/2-(c.latitude-origin.latitude)*110700/scale)
                }
                let bounds = CGRect(origin:.zero,size:size)
                context.fill(Path(bounds),with:.color(Color(uiColor:.secondarySystemBackground)))
                let radius = 1+Int(max(size.width,size.height)*scale/1000)
                var lines = [Path(),Path(),Path()]
                var used = Set<Int>()
                var labels = [(String,CGPoint)]()
                for row in streets.nearby(origin,radius) {
                    for id in row {
                        let a = xy(streets.point(id))
                        for edge in streets.edges(id) {
                            let other = streets.dest(edge)
                            if other <= id { continue }
                            let info = streets.meta(edge)
                            let k = min(2,(info >> 6) & 3)
                            if k == 0 && scale > 4 { continue }
                            let b = xy(streets.point(other))
                            lines[k].move(to:a)
                            lines[k].addLine(to:b)
                            let nameID = info >> 8
                            if used.contains(nameID) || !(k>0 || scale<=1) { continue }
                            let label = streets.names[nameID]
                            let mid = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
                            if !label.isEmpty && bounds.contains(mid) &&
                                !labels.contains(where:{ abs($0.1.x-mid.x)<125 && abs($0.1.y-mid.y)<34 }) {
                                used.insert(nameID); labels.append((label,mid))
                            }
                        }
                    }
                }
                for k in 0...2 {
                    context.stroke(lines[k],with:.color(k == 2 ? .orange.opacity(0.72) : .gray.opacity(0.46)),lineWidth:CGFloat(k+1)*1.6)
                }
                if let line = d.route?.polyline {
                    var path = Path()
                    for i in 0..<line.pointCount {
                        let pt = xy(line.points()[i].coordinate)
                        if i == 0 { path.move(to:pt) } else { path.addLine(to:pt) }
                    }
                    context.stroke(path,with:.color(.blue),lineWidth:7)
                }
                for (name,pt) in labels { context.draw(Text(name).font(.caption2.bold()),at:pt) }
                for c in d.cameras where bounds.contains(xy(c.point)) {
                    context.draw(Image(systemName:"camera.fill"),at:xy(c.point))
                }
                if let dst = d.target { context.draw(Image(systemName:"mappin.circle.fill"),at:xy(dst.point)) }
                if let loc = d.fix {
                    let p = xy(loc.coordinate)
                    context.fill(Path(ellipseIn:CGRect(x:p.x-8,y:p.y-8,width:16,height:16)),with:.color(.cyan))
                }
            }
            .gesture(DragGesture(minimumDistance:8).updating($offset) { v,o,_ in o = v.translation }.onEnded { v in
                center = .init(latitude:focus.latitude+v.translation.height*scale/110700,longitude:focus.longitude-v.translation.width*scale/104000)
            })
            .onTapGesture { pt in
                guard !d.active, !d.monitor else { return }
                let c = CLLocationCoordinate2D(latitude:origin.latitude-(pt.y-geo.size.height/2)*scale/110700,longitude:origin.longitude+(pt.x-geo.size.width/2)*scale/104000)
                d.plan(Place("Điểm đã chọn",c))
            }
            .overlay(alignment:.trailing) {
                VStack(spacing:20) {
                    Button { scale = max(0.5,scale/2) } label:{ Image(systemName:"plus") }
                    Button { scale = min(8,scale*2) } label:{ Image(systemName:"minus") }
                    Button { center = nil } label:{ Image(systemName:"location.fill") }
                }.font(.title2).padding().background(.regularMaterial,in:Capsule()).padding(8)
            }
            .overlay(alignment:.bottomLeading) { Text("Việt Nam · © OpenStreetMap contributors").font(.caption2).padding(4).background(.regularMaterial) }
            .overlay(alignment:.topLeading) {
                if !d.active && d.route != nil {
                    Button("Toàn tuyến") { showAll = true }.buttonStyle(.borderedProminent).padding(8)
                }
            }
            }
        }
            .onChange(of:d.routes.count) { _,count in if count > 0 { showAll = true } }
            .onChange(of:d.choice) { _,_ in showAll = true }
            .onChange(of:d.target?.id) { _,_ in if !d.active { center = d.target?.point } }
            .onChange(of:d.active || d.monitor) { _,_ in center = nil; scale = 2.0 }
    }
}

enum GoogleRoute {
    static func coordinate(_ input:String) -> (Double,Double)? {
        var value = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if let link = URLComponents(string:value), link.scheme == "https",
           ["maps.apple.com","www.google.com","maps.google.com"].contains(link.host ?? "") {
            let items = link.queryItems ?? []
            for key in ["destination","daddr","ll","coordinate","query","q"] {
                if let found = items.first(where:{$0.name == key})?.value { value = found; break }
            }
        }
        let pair = value.split(separator:",",omittingEmptySubsequences:false)
        guard pair.count == 2,let y = Double(pair[0].trimmingCharacters(in:.whitespaces)),
              let x = Double(pair[1].trimmingCharacters(in:.whitespaces)),
              (-90...90).contains(y),(-180...180).contains(x) else { return nil }
        return (y,x)
    }
    static func modeName(_ mode:Int) -> String {
        switch mode { case 1: return "Đi bộ"; case 2: return "Xe máy"; default: return "Ô tô" }
    }
}
// End GoogleRoute

import CarPlay
import Combine

// No restricted entitlement is requested by the sideload build.
@MainActor final class CarScene: NSObject, @preconcurrency CPTemplateApplicationSceneDelegate {
    private let drive = Drive.shared
    private var observation: AnyCancellable?
    private var template: CPMapTemplate?
    private var navigation: CPNavigationSession?
    private var lastInstruction = ""
    private var maneuver: CPManeuver?
    private var currentLine: MKPolyline?
    private var actionState = ""

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect controller: CPInterfaceController, to window: CPWindow) {
        window.rootViewController = UIHostingController(rootView: CarMap(d:drive))
        let map = CPMapTemplate()
        template = map
        controller.setRootTemplate(map, animated:false) { [weak self] ok,_ in
            if ok { self?.sync() }
        }
        observation = drive.objectWillChange.debounce(for:.milliseconds(120),scheduler:RunLoop.main).sink { [weak self] _ in
            self?.sync()
        }
    }
    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnect controller: CPInterfaceController, from window: CPWindow) {
        observation = nil
        navigation?.cancelTrip()
        navigation = nil
        currentLine = nil
        template = nil
        actionState = ""
        window.rootViewController = nil
    }
    private func sync() {
        guard let map = template else { return }
        let state = drive.active || drive.monitor ? "Dừng" : drive.route != nil ? "Bắt đầu" : drive.target != nil ? "Tìm tuyến" : "Cảnh báo"
        if state != actionState {
            actionState = state
            map.trailingNavigationBarButtons = [CPBarButton(title:state) { [weak self] _ in
                guard let d = self?.drive else { return }
                if d.active || d.monitor { d.stop() }
                else if d.route != nil { d.begin() }
                else if d.target == nil { d.watchRoad() }
                else if let target = d.target { d.plan(target) }
            }]
        }
        guard drive.active, let dest = drive.target, let route = drive.route else {
            if drive.notice.hasPrefix("Đã đến") { navigation?.finishTrip() } else { navigation?.cancelTrip() }
            navigation = nil
            currentLine = nil
            return
        }
        if currentLine !== route.polyline {
            navigation?.cancelTrip()
            let choice = CPRouteChoice(summaryVariants:[route.name.isEmpty ? "Lộ Trình" : route.name],additionalInformationVariants:["Lộ Trình"],selectionSummaryVariants:[dest.name])
            let item = MKMapItem(placemark:MKPlacemark(coordinate:dest.point))
            item.name = dest.name
            let trip = CPTrip(origin:MKMapItem.forCurrentLocation(),destination:item,routeChoices:[choice])
            navigation = map.startNavigationSession(for:trip)
            currentLine = route.polyline
            lastInstruction = ""
        }
        let index = drive.step+1
        let text = drive.misses > 0 ? "Đang kiểm tra tuyến" : drive.steps.indices.contains(index) ? drive.steps[index].instructions : "Đến gần điểm đích"
        if text != lastInstruction {
            let turn = CPManeuver()
            turn.instructionVariants = [text]
            navigation?.upcomingManeuvers = [turn]
            maneuver = turn
            lastInstruction = text
        }
        if let turn = maneuver {
            let seconds = route.expectedTravelTime * drive.next / max(route.distance,1)
            let estimate = CPTravelEstimates(distanceRemaining:Measurement(value:drive.next,unit:UnitLength.meters),timeRemaining:seconds)
            navigation?.updateEstimates(estimate,for:turn)
        }
    }
}
private struct CarMap: View {
    @ObservedObject var d: Drive
    var body: some View {
        ZStack(alignment:.bottom) {
            if d.offline, let streets = d.streets {
                StreetCanvas(d:d,streets:streets).allowsHitTesting(false)
            } else {
                Map(initialPosition:.userLocation(followsHeading:true,fallback:.automatic),interactionModes:[]) {
                    UserAnnotation()
                    if let r = d.route { MapPolyline(r.polyline).stroke(.blue,lineWidth:7) }
                    if let p = d.target { Marker(p.name,coordinate:p.point) }
                }.mapControlVisibility(.hidden)
            }
            HStack {
                if d.roadLimit > 0 { Text("\(d.roadLimit)").bold().padding(9).background(.white,in:Circle()).foregroundStyle(.black).overlay(Circle().stroke(.red,lineWidth:3)) }
                Text(d.staleGPS ? "Đang chờ vị trí mới" : !d.warning.isEmpty ? d.warning : d.active ? d.instruction : d.monitor ? "Đang cảnh báo" : d.target?.name ?? "Chọn đích trên iPhone khi dừng xe")
                    .lineLimit(2).font(.headline)
            }.padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)).padding()
        }
    }
}

private struct RouteOverview: View {
    @ObservedObject var d: Drive
    let detail: () -> Void
    var body: some View {
        Canvas { ctx,size in
            let rect = d.routes.reduce(MKMapRect.null) { $0.union($1.polyline.boundingMapRect) }
            guard !rect.isNull else { return }
            let scale = min(max(1,size.width-64)/max(rect.width,1),max(1,size.height-98)/max(rect.height,1))
            func screen(_ p: MKMapPoint) -> CGPoint {
                CGPoint(x:size.width/2+(p.x-rect.midX)*scale,y:size.height/2+6+(p.y-rect.midY)*scale)
            }
            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Color(uiColor:.secondarySystemBackground)))
            var grid = Path()
            for x in stride(from:0.0,to:Double(size.width),by:32) {
                grid.move(to:CGPoint(x:x,y:0));grid.addLine(to:CGPoint(x:x,y:size.height))
            }
            for y in stride(from:0.0,to:Double(size.height),by:32) {
                grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:size.width,y:y))
            }
            ctx.stroke(grid,with:.color(.secondary.opacity(0.12)),lineWidth:0.6)
            for i in d.routes.indices.filter({$0 != d.choice}) + [d.choice] where d.routes.indices.contains(i) {
                let line = d.routes[i].polyline
                guard line.pointCount>1 else { continue }
                var path = Path()
                for j in 0..<line.pointCount {
                    let p = screen(line.points()[j])
                    if j == 0 { path.move(to:p) } else { path.addLine(to:p) }
                }
                let chosen = i == d.choice
                ctx.stroke(path,with:.color(.white),style:StrokeStyle(lineWidth:chosen ? 10 : 7,lineCap:.round,lineJoin:.round))
                ctx.stroke(path,with:.color(chosen ? Color(red:0.0,green:0.52,blue:0.48) : .gray),style:StrokeStyle(lineWidth:chosen ? 7 : 4,lineCap:.round,lineJoin:.round))
                if chosen {
                    for j in [0,line.pointCount-1] {
                        let point = screen(line.points()[j])
                        let pin = Path(ellipseIn:CGRect(x:point.x-9,y:point.y-9,width:18,height:18))
                        ctx.fill(pin,with:.color(j == 0 ? .blue : .red))
                        ctx.stroke(pin,with:.color(.white),lineWidth:3)
                    }
                }
            }
        }
        .overlay(alignment:.topLeading) {
            Text("Sơ đồ tuyến · \(d.routes.count) lựa chọn").font(.caption.bold()).padding(10).background(.regularMaterial,in:Capsule()).padding(6)
        }
        .overlay(alignment:.bottomTrailing) {
            Button("Xem đường phố",action:detail).buttonStyle(.borderedProminent).padding(6)
        }
        .overlay(alignment:.bottomLeading) { Text("© OpenStreetMap contributors").font(.caption2).padding(6) }
    }
}
