import ActivityKit
import WidgetKit
import SwiftUI

@main struct NavigationWidget:Widget {
    var body:some WidgetConfiguration {
        ActivityConfiguration(for:TripActivity.self) { c in
            HStack(spacing:16) {
                VStack {
                    Image(systemName:c.isStale ? "location.slash" : c.state.icon).font(.title)
                    Text(c.isStale ? "GPS" : c.state.next).bold()
                }.foregroundStyle(.mint)
                VStack(alignment:.leading,spacing:5) {
                    Text(c.isStale ? "Mở Lộ Trình để cập nhật" : c.state.turn).font(.headline).lineLimit(2)
                    if !c.isStale {
                        Text(c.state.alert.isEmpty ? "Còn "+c.state.left : c.state.alert)
                            .foregroundStyle(c.state.alert.isEmpty ? Color.white : Color.orange).font(.subheadline).lineLimit(2)
                    }
                }
                Spacer()
            }.padding().foregroundStyle(.white).activityBackgroundTint(Color(red:0.03,green:0.15,blue:0.2)).activitySystemActionForegroundColor(.mint)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName:c.isStale ? "location.slash" : c.state.icon).foregroundStyle(.mint) }
                DynamicIslandExpandedRegion(.trailing) { Text(c.isStale ? "GPS" : c.state.next).bold() }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack {
                        Text(c.isStale ? "Chờ cập nhật" : c.state.turn).lineLimit(2)
                        if !c.isStale { Text(c.state.alert.isEmpty ? "Còn "+c.state.left : c.state.alert).foregroundStyle(.orange).lineLimit(1) }
                    }
                }
            } compactLeading: { Image(systemName:c.isStale ? "location.slash" : c.state.icon).foregroundStyle(.mint) }
            compactTrailing: { Text(c.isStale ? "GPS" : c.state.next).font(.caption2) }
            minimal: { Image(systemName:c.isStale ? "location.slash" : c.state.icon) }
        }
    }
}
