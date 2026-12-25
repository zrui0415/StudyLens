import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ReviewWidgets: WidgetBundle {
    var body: some Widget { ReviewProgressWidget() }
}
struct ReviewProgressWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReviewProgressAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "book.closed").foregroundStyle(.mint)
                VStack(alignment: .leading) {
                    Text("拾题 · 复习").font(.caption).foregroundStyle(.secondary)
                    Text(context.state.label).font(.headline)
                }
                Spacer()
                Image(systemName: context.state.icon)
            }.padding().activityBackgroundTint(.black).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("拾题", systemImage: "book.closed").foregroundStyle(.mint) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.state.label).font(.headline) }
            } compactLeading: {
                Image(systemName: "book.closed").foregroundStyle(.mint)
            } compactTrailing: {
                Image(systemName: context.state.icon).foregroundStyle(.mint)
            } minimal: {
                Image(systemName: "book.closed").foregroundStyle(.mint)
            }
        }
    }
}
