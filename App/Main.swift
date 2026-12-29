import SwiftUI
import UniformTypeIdentifiers
import MapKit
import AVFoundation

@main struct LoTrinhApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

struct Dashboard: View {
    @StateObject private var d = Drive()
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
        .safeAreaInset(edge:.top) {
            HStack {
                if d.active {
                    VStack(alignment:.leading) {
                        Text(d.instruction).font(.headline)
                        Text("Còn \(distance(d.next)) trong chặng").font(.caption)
                    }
                    Spacer()
                    Button { d.muted.toggle(); if d.muted { d.speaker.stopSpeaking(at:.immediate) } else { d.say(d.instruction) } } label: {
                        Image(systemName:d.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }
                } else {
                    Image(systemName:"location.north.circle.fill").foregroundStyle(.mint)
                    Text("Lộ Trình").font(.headline)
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
                if d.busy { ProgressView().frame(maxWidth:.infinity) }
                if !d.notice.isEmpty { Text(d.notice).font(.footnote).foregroundStyle(.secondary) }
                if d.active && !d.walking {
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
                if d.active { guidance }
                else if let p = d.target { options(p) }
                else { searchPanel }
            }.padding().frame(maxWidth:.infinity).background(.regularMaterial,in:RoundedRectangle(cornerRadius:24)).padding(10)
        }
        .sheet(isPresented:$settings) {
            NavigationStack {
                Form {
                    Section("Cảnh báo khi dẫn đường") {
                        Stepper(d.limit == 0 ? "Tốc độ · Tắt" : "Ngưỡng \(d.limit) km/h",value:$d.limit,in:0...130,step:5)
                        Text("GPS tự tra giới hạn OSM khi xe đang chạy. Nếu đặt thêm ngưỡng cá nhân, ứng dụng cảnh báo theo mức thấp hơn. Luôn tuân thủ biển báo thực tế.").font(.caption)
                    }
                    Section("Camera · bán kính 300 m") {
                        Toggle("Thêm camera quan sát TP.HCM và Đà Nẵng",isOn:$d.observations)
                        Text("Nút giao AI là vị trí ước tính, không phải tọa độ từng thiết bị.").font(.caption)
                        Link("Danh sách Công an Hà Nội qua Dân trí",destination:URL(string:"https://dantri.com.vn/thoi-su/chi-tiet-danh-sach-vi-tri-lap-dat-gan-4300-camera-ai-o-ha-noi-20260401235825954.htm")!)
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
                    Section("Màn hình khóa") {
                        Text("Bấm Bắt đầu trước khi khóa máy. Bật Hoạt động trực tiếp trong Cài đặt để xem chỉ dẫn. Vị trí được cập nhật khi đang dẫn đường. Nhấn Dừng để kết thúc.")
                    }
                    Section("Apple Watch") {
                        Text("Trong Watch → Đồng hồ của tôi → Ứng dụng có sẵn, chọn Cài đặt. Nếu thiếu ứng dụng, hãy kiểm tra chữ ký watchOS.")
                        Button("Kiểm tra kết nối") { d.notice = d.wrist.status; settings = false }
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
        .onAppear { d.locate() }
        .onChange(of:d.active) { _, value in UIApplication.shared.isIdleTimerDisabled = value }
    }
    var searchPanel: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"magnifyingglass")
                TextField("Bạn muốn đi đâu?",text:$query).focused($focus).submitLabel(.search).onSubmit { find(query) }
                if !query.isEmpty {
                    Button { query = ""; d.stop() } label: { Image(systemName:"xmark.circle.fill") }
                }
                Button("Tìm") { find(query) }.bold()
            }.padding(12).background(.background,in:Capsule())
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(["Trạm xăng","Trạm sạc","Cà phê","Bãi đỗ xe","ATM","Bệnh viện","Nhà thuốc"],id: \.self) { q in
                        Button(q) { find(q) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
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
            if d.mode == 2 { Text("Gửi vị trí và đích tới Valhalla (OSM). Kiểm tra biển cấm xe máy trước khi đi.").font(.caption) }
            if let r = d.route {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(d.routes.indices,id: \.self) { i in
                            let item = d.routes[i]
                            Button("\(Int(ceil(item.expectedTravelTime/60))) phút · \(distance(item.distance))") {
                                d.choice = i
                                d.camera = .rect(item.polyline.boundingMapRect)
                            }.buttonStyle(.bordered).tint(i == d.choice ? ocean : Color.gray)
                        }
                    }
                }
                Text(r.name).font(.caption)
                HStack {
                    Button("Các chặng") { details = true }
                    Spacer()
                    Button("Bắt đầu") { d.begin() }.buttonStyle(.borderedProminent)
                }
            } else if !d.busy { Button("Tìm tuyến") { d.plan(p) }.buttonStyle(.borderedProminent) }
        }
    }
    var guidance: some View {
        HStack {
            VStack(alignment:.leading) {
                Text(distance(d.remaining)).font(.title.bold())
                Text("\(Int(max(0,d.fix?.speed ?? 0)*3.6)) km/h").monospacedDigit()
            }
            Spacer()
            Button("Các chặng") { details = true }
            Button("Dừng",role:.destructive) { query = ""; d.stop() }.buttonStyle(.borderedProminent)
        }
    }
}
