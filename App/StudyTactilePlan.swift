import Foundation

// A tactile representation of an already displayed, manually reviewed answer.
struct StudyTactilePlan: Codable, Equatable {
    let groups: [Int]
    let interval: Double
    let groupGap: Double
    let duration: Double

    static func make(answer: String, kind: ReviewQuestionKind, question: String,
                     duration: Double, interval: Double) -> Self? {
        let groups: [Int]
        if kind == .judgment {
            switch TextReview.judgmentSymbol(answer) {
            case "✔️": groups = [1]
            case "✖️": groups = [2]
            default: return nil
            }
        } else if kind == .choice {
            let cleaned = answer.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard cleaned.range(of: #"^[A-Z](?:[\s,，、;；]*[A-Z])*[。.]?$"#, options: .regularExpression) != nil else { return nil }
            let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
            let available = Set(question.components(separatedBy: .newlines).compactMap { line -> Character? in
                guard line.range(of: #"^[A-Z]\.\s+\S"#, options: .regularExpression) != nil else { return nil }
                return line.first
            })
            let labels = cleaned.filter { $0.isASCII && $0.isLetter }
            guard !labels.isEmpty, labels.count <= available.count,
                  Set(labels).count == labels.count, labels.allSatisfy({ available.contains($0) }) else { return nil }
            groups = labels.sorted().compactMap { alphabet.firstIndex(of: $0).map { $0 + 1 } }
        } else { return nil }
        return Self(groups: groups, interval: min(2, max(0.1, interval.isFinite ? interval : 0.5)),
                    groupGap: max(1.5, min(6, max(0.1, interval.isFinite ? interval : 0.5) * 3)),
                    duration: min(0.8, max(0.05, duration.isFinite ? duration : 0.2)))
    }

    // Apple Shortcuts supplies the vibration pulse. Its duration is system-defined.
    var shortcutWaits: [Double] {
        groups.enumerated().flatMap { groupIndex, count in
            (0..<count).map { pulse in
                if pulse + 1 < count { return interval }
                return groupIndex + 1 < groups.count ? groupGap : 0.1
            }
        }
    }

    var events: [Double] {
        var offsets: [Double] = []
        var offset = 0.0
        for (index, count) in groups.enumerated() {
            for pulse in 0..<count {
                offsets.append(offset)
                offset += duration
                if pulse + 1 < count { offset += interval }
            }
            if index + 1 < groups.count { offset += groupGap }
        }
        return offsets
    }
}

enum StudyTactileStore {
    private struct Pending: Codable {
        let plan: StudyTactilePlan
        let expires: Date
    }
    private static let key = "approvedStudyTactilePlan"
    static func prepare(_ plan: StudyTactilePlan) {
        if let data = try? JSONEncoder().encode(Pending(plan: plan, expires: Date().addingTimeInterval(120))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
    static func take() -> StudyTactilePlan? {
        defer { clear() }
        guard let data = UserDefaults.standard.data(forKey: key),
              let pending = try? JSONDecoder().decode(Pending.self, from: data),
              pending.expires > Date() else { return nil }
        return pending.plan
    }
}


enum SelectedStudyReviewGuard {
    static func permits(_ raw: String) -> Bool {
        let text = raw.filter { !$0.isWhitespace }
        let ongoing = #"考试进行中|考试中|正在考试|监考中|考试剩余时间|剩余答题时间|禁止使用AI|禁止使用人工智能|不允许使用AI|禁止外部辅助|正在测验"#
        guard text.range(of: ongoing, options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        // An active submission or countdown control takes priority over any review-like text.
        let activeControl = #"(?m)^\s*(?:交卷|提交试卷|提交答案|确认交卷|确认提交|结束考试|剩余时间\s*[:：].*|答题倒计时.*)\s*$"#
        guard raw.range(of: activeControl, options: .regularExpression) == nil else { return false }
        let assessment = #"考试详情|考试界面|提交试卷|交卷|答题卡|考试时间|考试剩余"#
        if text.range(of: assessment, options: .regularExpression) == nil { return true }
        let reviewed = #"考试已结束|已交卷|交卷成功|已提交|考试回顾|成绩已公布|答案解析|正确答案[:：]"#
        if text.range(of: reviewed, options: .regularExpression) != nil { return true }

        // A completed question's separate answer-summary card is not an active answer choice.
        // Accept the documented post-review layout only when the card follows actual options
        // (or an explicitly graded judgment response), and never if an active control was found.
        let card = #"(?m)^\s*我\s*的\s*(?:答\s*案|作\s*答)\s*[:：]\s*([✔✓√✖✗×❌✅]?\s*[A-HＡ-Ｈa-h](?:[\s、,，]+[A-HＡ-Ｈa-h])?|[✔✓√✖✗×❌✅]?\s*(?:正确|错误|对|错))\s*(?:$|\n)"#
        guard let summary = raw.range(of: card, options: .regularExpression) else { return false }
        let preceding = String(raw[..<summary.lowerBound])
        let optionRows = preceding.components(separatedBy: .newlines).filter {
            $0.range(of: #"^\s*[A-HＡ-Ｈa-h]\s*[.、．:：)）｡。]"#, options: .regularExpression) != nil
        }
        if optionRows.count >= 2 { return true }
        let summaryText = String(raw[summary])
        return preceding.contains("判断题") &&
            summaryText.range(of: #"[✔✓√✖✗×❌✅]|正确|错误"#, options: .regularExpression) != nil
    }
}
