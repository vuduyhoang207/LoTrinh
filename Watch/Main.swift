import SwiftUI
import WatchKit
import WatchConnectivity

final class Receiver:NSObject,ObservableObject,WCSessionDelegate {
    @Published var text = "Mở Lộ Trình trên iPhone"
    @Published var detail = ""
    @Published var alert = ""
    @Published var last = 0.0
    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func fetch() {
        let session = WCSession.default
        if session.activationState == .activated && session.isReachable {
            session.sendMessage(["sync":true],replyHandler:{ self.accept($0) },errorHandler:{ _ in })
        }
    }
    func sessionReachabilityDidChange(_ session:WCSession) { fetch() }
    func accept(_ m:[String:Any]) {
        DispatchQueue.main.async {
            guard let t = m["time"] as? Double,t > self.last else { return }
            self.last = t
            let instruction = m["text"] as? String ?? ""
            let warning = m["warning"] as? String ?? ""
            if Date().timeIntervalSince1970-t < 30 && (instruction != self.text || (!warning.isEmpty && self.alert.isEmpty)) {
                WKInterfaceDevice.current().play(.notification)
            }
            self.text = instruction
            self.detail = m["detail"] as? String ?? ""
            self.alert = warning
        }
    }
    func session(_ session:WCSession,activationDidCompleteWith state:WCSessionActivationState,error:Error?) { accept(session.receivedApplicationContext); fetch() }
    func session(_ session:WCSession,didReceiveApplicationContext data:[String:Any]) { accept(data) }
    func session(_ session:WCSession,didReceiveMessage message:[String:Any]) { accept(message) }
}
@main struct WatchApp:App {
    @StateObject var state = Receiver()
    var body:some Scene {
        WindowGroup {
            TimelineView(.periodic(from:.now,by:5)) { context in
                ScrollView {
                    Button("Đồng bộ") { state.fetch() }
                    Image(systemName:"location.north.fill").foregroundStyle(.mint)
                    if state.last > 0 && context.date.timeIntervalSince1970-state.last > 45 {
                        Text("Chờ cập nhật từ iPhone")
                    } else {
                        Text(state.detail).bold().foregroundStyle(.mint)
                        Text(state.text)
                        Text(state.alert).foregroundStyle(.orange)
                    }
                }
            }
        }
    }
}
