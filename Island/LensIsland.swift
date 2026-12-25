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
    private func compact(_ state: SessionAttributes.ContentState, limit: Int) -> String {
        if state.symbol == "–" { return "识" }
        return state.symbol.count > limit ? "•••" : state.symbol
    }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
                if context.state.message.isEmpty {
                    Text(context.state.symbol).font(.title3.bold()).lineLimit(3).minimumScaleFactor(0.65)
                    Spacer()
                } else {
                    VStack(alignment: .leading) {
                        Text("拾题").font(.caption).foregroundStyle(.secondary)
                        Text(context.state.message).font(.headline)
                    }
                    Spacer()
                    Text(context.state.symbol).font(.title2.bold().monospacedDigit())
                }
            }
            .padding().activityBackgroundTint(.black).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("拾题", systemImage: "text.viewfinder").foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.message.isEmpty { Text(context.state.symbol).font(.headline) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.message.isEmpty ? context.state.symbol : context.state.message)
                        .font(.headline).lineLimit(3).minimumScaleFactor(0.65)
                }
            } compactLeading: {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
            } compactTrailing: {
                Text(compact(context.state, limit: 5)).font(.headline.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.65)
            } minimal: {
                Text(compact(context.state, limit: 3)).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(.mint)
            }
        }
    }
}
