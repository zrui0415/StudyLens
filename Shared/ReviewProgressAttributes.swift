import ActivityKit

struct ReviewProgressAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Stage: String, Codable, Hashable { case processing, finished, failed }
        let stage: Stage
        var answer: String? = nil
        var compactFeedback: Bool = false
        var label: String {
            switch stage {
            case .processing: return "正在生成自学反馈"
            case .finished: return "复习内容已就绪"
            case .failed: return "请打开拾题检查"
            }
        }
        var icon: String {
            switch stage {
            case .processing: return "ellipsis"
            case .finished: return "checkmark"
            case .failed: return "exclamationmark"
            }
        }
    }
}
