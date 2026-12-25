import ActivityKit
import SwiftUI
import WidgetKit

@main
struct StudyLensWidgets: WidgetBundle {
    var body: some Widget {
        LensIsland()
    }
}

struct LensIsland: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
                VStack(alignment: .leading) {
                    Text("拾题").font(.caption).foregroundStyle(.secondary)
                    Text(context.state.message).font(.headline)
                }
                Spacer()
                Text(context.state.symbol).font(.title2.bold().monospacedDigit())
            }
            .padding().activityBackgroundTint(.black).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("拾题", systemImage: "text.viewfinder").foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.symbol).font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.message).font(.subheadline)
                }
            } compactLeading: {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
            } compactTrailing: {
                Text(context.state.symbol == "–" ? "识" : context.state.symbol).font(.headline.monospacedDigit())
            } minimal: {
                Text(context.state.symbol == "–" ? "识" : context.state.symbol).font(.caption2.bold()).minimumScaleFactor(0.6)
                    .foregroundStyle(.mint)
            }
        }
    }
}
