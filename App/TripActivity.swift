import ActivityKit
import Foundation
struct TripActivity:ActivityAttributes {
    struct ContentState:Codable,Hashable {
        let turn:String
        let next:String
        let left:String
        let alert:String
        var icon:String {
            let s = turn.lowercased()
            if s.contains("quay đầu") || s.contains("u-turn") { return "arrow.uturn.down" }
            if s.contains("trái") || s.contains("left") { return "arrow.turn.up.left" }
            if s.contains("phải") || s.contains("right") { return "arrow.turn.up.right" }
            return "location.north.fill"
        }
    }
}
