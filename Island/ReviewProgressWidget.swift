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
                    Text("拾题 · 自学复习").font(.caption).foregroundStyle(.secondary)
                    Text(context.state.label).font(.headline)
                    // Lock Screen displays status only; answer is in the expanded island.
                }
                Spacer()
                Image(systemName: context.state.icon)
            }.padding().activityBackgroundTint(.clear).foregroundStyle(.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("自学复习", systemImage: "book.closed").foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let answer = context.state.answer, !context.isStale {
                        Text(answer).font(.subheadline.bold()).lineLimit(4)
                            .minimumScaleFactor(0.75).privacySensitive()
                    } else {
                        Text(context.isStale ? "反馈已过期" : context.state.label).font(.headline)
                    }
                }
            } compactLeading: {
                Image(systemName: "book.closed").foregroundStyle(.mint)
            } compactTrailing: {
                if context.state.compactFeedback, !context.isStale, let answer = context.state.answer {
                    Text(answer).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6).privacySensitive()
                } else {
                    Image(systemName: context.state.icon).foregroundStyle(.mint)
                }
            } minimal: {
                Image(systemName: "book.closed").foregroundStyle(.mint)
            }
        }
    }
}
