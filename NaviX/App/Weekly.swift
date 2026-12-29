import Foundation
import CoreLocation
import SwiftUI

struct Snapshot: Decodable {
    let stamp: Int
    let points: [Signs.Sign]
    let cameras: [Site]
    let speeds: Data
    static func read(_ data: Data) throws -> Snapshot {
        let s = try JSONDecoder().decode(Self.self,from:data)
        guard (7000000...30000000).contains(s.speeds.count), s.speeds.count%20 == 0,
              (15000...300000).contains(s.points.count), (35...30000).contains(s.cameras.count),
              s.points.allSatisfy({ (7000000...25000000).contains($0.y) && (100000000...119000000).contains($0.x) && $0.h.count == 3 && (1...127).contains($0.h[0]) && $0.h[1]>=0 && $0.h[2]<=1440 && $0.h[2]>$0.h[1] && $0.label.count<80 }),
              s.cameras.allSatisfy({ (7...25).contains($0.lat) && (100...119).contains($0.lon) && $0.label.count<80 })
        else { throw URLError(.cannotDecodeContentData) }
        return s
    }
}
struct Station: Codable,Identifiable {
    let id:Int
    let name,road:String
    let lat,lon:Double
}
struct VEC: Codable {
    let stations:[Station]
    let prices:[String:Int]
    func price(_ a:Int,_ b:Int) -> Int? { prices["\(a)-\(b)"] }
    static func fetch() async throws -> Self {
        struct Page<T:Decodable>: Decodable {let items:[T]; let totalCount:Int}
        struct Highway: Decodable {let id:Int; let name:String}
        struct Category: Decodable {let key:String}
        struct Stop: Decodable {let id:Int; let name,lat,lng:String; let type:Category?}
        struct Rate: Decodable {
            let type:Category?
            let price,firstPrice,secondPrice:String?
            let r_fromStationFK_c_stationInfoId,r_toStationFK_c_stationInfoId:Int?
        }
        func load<T:Decodable>(_ path:String) async throws -> Page<T> {
            let url = URL(string:"https://www.expressway.com.vn/o/c/"+path)!
            let (d,r) = try await URLSession.shared.data(from:url)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(Page<T>.self,from:d)
        }
        let roads:Page<Highway> = try await load("highways")
        var stations = [Station]()
        for road in roads.items {
            let results:Page<Stop> = try await load("highways/\(road.id)/stationInfoAndHighwayFK?page=1&pageSize=100")
            for x in results.items where x.type?.key == "tollStation" {
                stations.append(Station(id:x.id,name:x.name,road:road.name.trimmingCharacters(in:.whitespaces),lat:Double(x.lat) ?? 0,lon:Double(x.lng) ?? 0))
            }
        }
        var prices = [String:Int]()
        let ids = Set(stations.map(\.id))
        for page in 1...50 {
            let rates:Page<Rate> = try await load("tollstationinfos/?pageSize=200&page=\(page)")
            guard rates.totalCount <= 10000 else { throw URLError(.badServerResponse) }
            for x in rates.items where x.type?.key == "1" {
                guard let a=x.r_fromStationFK_c_stationInfoId, let b=x.r_toStationFK_c_stationInfoId, ids.contains(a),ids.contains(b) else {continue}
                let v = Int(x.price ?? "") ?? ((Int(x.firstPrice ?? "") ?? 0)+(Int(x.secondPrice ?? "") ?? 0))
                if (1...5000000).contains(v) { prices["\(a)-\(b)"] = v }
            }
            if page*200 >= rates.totalCount { break }
        }
        guard stations.count>=40, prices.count>=400 else { throw URLError(.cannotDecodeContentData) }
        return Self(stations:stations,prices:prices)
    }
}
struct TollSheet:View {
    @ObservedObject var traffic:Traffic
    @State private var start = 0
    @State private var end = 0
    @Environment(\.dismiss) var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section("Xe nhóm 1 · Dữ liệu VEC") {
                    Picker("Trạm vào",selection:$start) {
                        Text("Chọn trạm").tag(0)
                        ForEach(traffic.vec.stations) { s in Text(s.name+" · "+s.road).tag(s.id) }
                    }.onChange(of:start) { end = 0 }
                    Picker("Trạm ra",selection:$end) {
                        Text("Chọn trạm").tag(0)
                        ForEach(traffic.vec.stations.filter{traffic.vec.price(start,$0.id) != nil}) { s in Text(s.name).tag(s.id) }
                    }
                    if let amount = traffic.vec.price(start,end) {
                        Text(amount,format:.currency(code:"VND").precision(.fractionLength(0))).font(.title.bold())
                    }
                    Link("Đối chiếu bảng phí VEC",destination:URL(string:"https://www.expressway.com.vn/web/guest/trangchu/thongtintructuyen/cuocphituyenduong")!)
                }
                Section("Dữ liệu") {
                    Text(traffic.status)
                    Text(traffic.feeStatus)
                    Text("Camera quan sát và nút giao AI chưa xác nhận xử phạt. Cảnh báo theo vị trí có thể nhầm đường song hành.")
                    Link("© OpenStreetMap · ODbL",destination:URL(string:"https://www.openstreetmap.org/copyright")!)
                }
            }.navigationTitle("Phí cao tốc").toolbar { Button("Xong"){dismiss()} }
        }
    }
}
