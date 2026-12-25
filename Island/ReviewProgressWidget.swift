import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ReviewWidgets: WidgetBundle {
    var body: some Widget { ReviewProgressWidget() }
}

struct ReviewProgressWidget: Widget {
    private func compact(_ state: ReviewProgressAttributes.ContentState,
                         stale: Bool, limit: Int) -> String {
        if stale { return "–" }
        if let answer = state.answer, !answer.isEmpty {
            return answer.count > limit ? "•••" : answer
        }
        switch state.stage {
        case .idle: return "–"
        case .processing: return "…"
        case .finished: return "✓"
        case .failed: return "?"
        }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReviewProgressAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
                VStack(alignment: .leading) {
                    Text("拾题 · 自学复习").font(.caption).foregroundStyle(.secondary)
                    Text(context.state.label).font(.headline)
                }
                Spacer()
                Image(systemName: context.state.icon)
            }
            .padding().activityBackgroundTint(.clear).foregroundStyle(.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if context.state.answer == nil || context.isStale {
                        Label("拾题", systemImage: "text.viewfinder").foregroundStyle(.mint)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.answer == nil {
                        Text(compact(context.state, stale: context.isStale, limit: 5)).font(.headline)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let answer = context.state.answer, !context.isStale {
                        Text(answer)
                            .font(.system(size: 9, weight: .semibold))
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .privacySensitive()
                    } else {
                        Text(context.isStale ? "反馈已过期" : context.state.label)
                            .font(.headline).lineLimit(3).minimumScaleFactor(0.65)
                    }
                }
            } compactLeading: {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
            } compactTrailing: {
                Text(compact(context.state, stale: context.isStale, limit: 5))
                    .font(.headline.monospacedDigit()).lineLimit(1)
                    .minimumScaleFactor(0.65).privacySensitive()
            } minimal: {
                Text(compact(context.state, stale: context.isStale, limit: 3))
                    .font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(.mint).privacySensitive()
            }
        }
    }
}
