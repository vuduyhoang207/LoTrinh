import SwiftUI
import MapKit
import AVFoundation

@main struct LoTrinhApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

struct Dashboard: View {
    @StateObject private var d = Drive()
    @State private var query = ""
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
                if d.active { guidance }
                else if let p = d.target { options(p) }
                else { searchPanel }
            }.padding().frame(maxWidth:.infinity).background(.regularMaterial,in:RoundedRectangle(cornerRadius:24)).padding(10)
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
            Picker("Phương tiện",selection:$d.walking) {
                Text("Ô tô").tag(false)
                Text("Đi bộ").tag(true)
            }.pickerStyle(.segmented).onChange(of:d.walking) { _,_ in d.plan(p) }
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
