import Foundation
import CoreGraphics

struct TextFilter: Codable, Equatable {
    var top = 6
    var bottom = 3
    var left = 0
    var right = 0
    var blocked = ""
    var previewOnly = false
    // Missing in the 0.2.2 preferences. Keep the user's crop and blocked terms.
    var sendConflicts: Bool?
    var allowsPartial: Bool {
        get { sendConflicts ?? true }
        set { sendConflicts = newValue }
    }
    var terms: [String] {
        blocked.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.sorted { $0.count > $1.count }
    }
    var region: CGRect {
        let x = min(max(0, left), 35), y = min(max(0, bottom), 40)
        let w = 100 - x - min(max(0, right), 35)
        let h = 100 - y - min(max(0, top), 50)
        return CGRect(x: CGFloat(x) / 100, y: CGFloat(y) / 100,
                      width: CGFloat(w) / 100, height: CGFloat(h) / 100)
    }
    private static let key = "onDeviceTextFilter1"
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

enum FilterIssue: LocalizedError, Equatable {
    case vision, empty, tooLarge, noStem, missingOptions, gap(String, String), blank(String)
    case sensitive, masked, timeout
    var canRetry: Bool {
        switch self {
        case .empty, .noStem, .missingOptions, .gap, .blank, .vision: return true
        default: return false
        }
    }
    var errorDescription: String? {
        switch self {
        case .vision: return "文字识别失败，请等页面稳定后重试。"
        case .empty: return "选区里没读到可用文字。请检查共享状态和识别范围。"
        case .tooLarge: return "选区内容过多，请将范围缩小到一道题。"
        case .noStem: return "没找到题干。请保留题号、题干开头和选项。"
        case .missingOptions: return "没有读到至少两个完整选项。请保留左侧选项字母和底部选项。"
        case let .gap(expected, found): return "未确认选项 \(expected)，接下来读到了 \(found)。请检查选项标号和正文。"
        case .blank(let label): return "读到了 \(label) 的标号，但没有选项正文。请让文字完整可见。"
        case .sensitive: return "检测到疑似隐私信息，已阻止发送。请避开通知、账号或验证码。"
        case .masked: return "屏蔽词与题目结构冲突。请检查是否屏蔽了选项字母、题号或常用文字。"
        case .timeout: return "没有及时取得识别结果。请检查共享状态，等页面稳定后再试。"
        }
    }
}

struct Reading {
    let question: String
    let sample: Bool
    var partial = false
}

// Filter within the OCR region. Do not fall back to raw OCR when parsing fails.
enum ExerciseText {
    private static let typePattern = #"^[\[【(（]?(?:单项选择|多项选择|单选|多选|判断|填空|简答|问答|计算|论述|选择)题[\]】)）]?\s*[:：]?\s*"#
    private static let score = #"^(?:第\s*)?\d{1,3}\s*(?:[.、．)）题]|题[.、．]?)?\s*[（(]\s*\d+(?:[.．]\d+)?\s*分\s*[）)]\s*"#
    private static let ordinal = #"^(?:第\s*\d{1,3}\s*题|\d{1,3}\s*[.、．)）](?!\d))\s*"#
    private static let option = #"^[A-Ha-hＡ-Ｈ](?:\s*[.、．:：)）｡。]\s*|\s+|$)"#
    private static let signal = #"[？?]|_{2,}|[（(]\s*[)）]|下列|以下哪|是否正确|正确的是|错误的是|哪一项|简述|请说明|试述|为什么|如何"#
    private static let footer = #"^(?:上一题|下一题|提交答案|交卷|确认提交|答案解析|参考答案|识别一次|结束共享|查看解析|返回首页|收藏本题|答题卡|提交试卷|暂存答案|本地样题)"#
    // Completed-review pages show a separate answer summary after the options.
    // Its repeated letter is not an option marker. Require an explicit heading.
    private static let reviewAnswerFooter = #"^(?:我\s*的\s*答\s*案|我\s*的\s*作\s*答|正\s*确\s*答\s*案|已\s*选\s*答\s*案)\s*(?:[:：].*|$)"#
    private static let noise = #"^(?:[a-zA-Z⚑⚐]?(?:取消)?标记(?:本题)?|[（(]?共\d+题[,，、]?\d*(?:[.．]\d+)?分?[）)]?|[（(]\d+(?:[.．]\d+)?分[）)]|返回|学习通|剩余时间.*|当前进度.*|[0-9]{1,2}[:：]\d\d(?::\d\d)?|[LlI]?\d{1,3}['′’]\d{1,2}["″”]?|[01Il|]*(?:[45]G[A+]?|LTE)\d{0,3}%?|单选练习SL4702|由DeepSeek回答)$"#
    private static let identity = #"^(?:姓名|学号|考号|班级|学校|考生号|准考证号)\s*[:：]|^[\p{Han}·]{1,6}\s*[(（]?\s*\d{6,14}\s*[)）]?$"#
    private static let sensitive = #"(?i)(验证码|动态口令|短信密码|api[\s_-]*key|bearer\s|sk-[a-z0-9_-]{10,}|https?://\S+\?|\b1[3-9]\d{9}\b|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|[\p{Han}·]{2,5}[（(]\d{6,14}[)）])"#

    private static func matches(_ text: String, _ regex: String) -> Bool {
        text.range(of: regex, options: .regularExpression) != nil
    }
    private static func trim(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func strip(_ line: String, _ regex: String) -> String {
        trim(line.replacingOccurrences(of: regex, with: "", options: .regularExpression))
    }
    private static func glue(_ previous: String, _ line: String) -> String {
        guard let last = previous.last, let next = line.first else { return previous + line }
        return previous + (last.isASCII && next.isASCII && last.isLetter && next.isLetter ? " " : "") + line
    }

    // Check a masked failure locally. Only the filtered parse can be returned.
    static func extract(_ raw: String, filter: TextFilter = TextFilter()) throws -> String {
        do { return try parse(raw, filter: filter) }
        catch let issue as FilterIssue {
            if issue.canRetry && !filter.terms.isEmpty {
                var control = filter
                control.blocked = ""
                if (try? parse(raw, filter: control)) != nil { throw FilterIssue.masked }
            }
            throw issue
        }
    }

    // A second local pass can recover labels changed by language correction.
    // Only use the original region. Prefer complete results over a redacted fallback.
    static func read(filter: TextFilter, repair: ((String, String) -> String?)? = nil,
                     recognize: (Bool) throws -> String) -> Result<Reading, FilterIssue> {
        var initial: FilterIssue?
        var candidate: String?
        for correction in [true, false] {
            var raw = ""
            do {
                raw = try recognize(correction)
                let question = try extract(raw, filter: filter)
                return .success(Reading(question: question, sample: Practice.matches(raw)))
            } catch {
                let issue = error as? FilterIssue ?? .vision
                switch issue {
                case .masked:
                    candidate = raw
                    initial = issue
                case .gap, .blank, .missingOptions:
                    if candidate == nil { candidate = raw }
                default:
                    if !issue.canRetry { return .failure(issue) }
                }
                if initial == nil || initial == .vision || initial == .empty { initial = issue }
                if issue == .masked { break }
            }
        }
        if case let .gap(expected, found)? = initial,
           let repaired = repair?(expected, found) {
            do {
                let text = try extract(repaired, filter: filter)
                return .success(Reading(question: text, sample: Practice.matches(repaired)))
            } catch FilterIssue.sensitive { return .failure(.sensitive) }
              catch { /* Use only the original selected region below. */ }
        }
        if filter.allowsPartial, let raw = candidate {
            do {
                // Find boundaries before applying user masks, then redact the
                // rendered question. Never forward the original OCR block.
                let parsed = try parse(raw, filter: TextFilter(), partial: true)
                let masked = try redact(parsed, terms: filter.terms)
                return .success(Reading(question: masked, sample: false, partial: true))
            } catch let issue as FilterIssue { return .failure(issue) }
              catch { return .failure(.noStem) }
        }
        return .failure(initial ?? .vision)
    }

    private static func maskRules(_ terms: [String]) throws -> [NSRegularExpression] {
        try terms.map { term in
            let pattern = term.filter { !$0.isWhitespace }.map {
                NSRegularExpression.escapedPattern(for: String($0))
            }.joined(separator: #"\s*"#)
            guard let rule = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
                throw FilterIssue.masked
            }
            return rule
        }
    }

    private static func redact(_ parsed: String, terms: [String]) throws -> String {
        var text = parsed
        for rule in try maskRules(terms) {
            text = rule.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "□")
        }
        let compact = text.filter { !$0.isWhitespace }
        guard !terms.contains(where: { compact.localizedCaseInsensitiveContains($0.filter { !$0.isWhitespace }) })
        else { throw FilterIssue.masked }
        guard !matches(text, sensitive), !matches(compact, sensitive) else { throw FilterIssue.sensitive }
        guard let stem = text.components(separatedBy: .newlines).first,
              stem.contains(where: { $0.isLetter || $0.isNumber }) else { throw FilterIssue.noStem }
        return text
    }

    private static func expandChoices(_ input: [String]) -> [String] {
        // Normalize labels, not the whole question (math and units can be case-sensitive).
        let circled = "ⒶⒷⒸⒹⒺⒻⒼⒽ"
        let letters = Array("ABCDEFGH")
        let wrapped = #"[（(【\[]\s*([A-Ha-hＡ-Ｈ])\s*[）)】\]]"#
        let split = #"[ \t　]+(?=[A-Ha-hＡ-Ｈ]\s*[.、．:：)）｡。])"#
        let packed = #"^([A-HＡ-Ｈ])(?=[\p{Han}0-9])"#
        let expanded = input.flatMap { source -> [String] in
            var line = source
            for (i, label) in circled.enumerated() where line.contains(label) {
                line = line.replacingOccurrences(of: String(label), with: " \(letters[i]). ")
            }
            if matches(trim(line), #"^[（(【\[]\s*[A-Ha-hＡ-Ｈ]\s*[）)】\]]"#) ||
                (matches(line, #"[（(【\[]A[）)】\]]"#) && matches(line, #"[（(【\[]B[）)】\]]"#)) {
                line = line.replacingOccurrences(of: wrapped, with: " $1. ", options: .regularExpression)
            }
            return trim(line).replacingOccurrences(of: split, with: "\n", options: .regularExpression)
                .components(separatedBy: "\n").map(trim).filter { !$0.isEmpty }
        }
        let hasA = expanded.contains { matches($0, #"^[AＡ](?:$|[\s.、．:：)）｡。0-9\p{Han}])"#) }
        let hasFollowing = expanded.contains { matches($0, #"^[B-HＢ-Ｈ](?:$|[\s.、．:：)）｡。0-9\p{Han}])"#) }
        guard hasA && hasFollowing else { return expanded }
        return expanded.map { $0.replacingOccurrences(of: packed, with: "$1. ", options: .regularExpression) }
    }

    private static func parse(_ raw: String, filter: TextFilter, partial: Bool = false) throws -> String {
        guard raw.count <= 24000 else { throw FilterIssue.tooLarge }
        // A code notification can look just like a name followed by a student ID.
        // Check before removing watermarks or applying user masks, even across lines.
        guard !matches(raw, #"验\s*证\s*码|动\s*态\s*口\s*令|短\s*信\s*密\s*码"#)
        else { throw FilterIssue.sensitive }
        let terms = filter.terms
        let masks = try maskRules(terms)
        var rows = raw.components(separatedBy: .newlines).map(trim).filter { !$0.isEmpty }
        guard rows.count <= 400 else { throw FilterIssue.tooLarge }
        // Collect name/ID echoes only in memory. A separate name and long number
        // commonly appear between a question and the first choice.
        var names = Set<String>()
        var ignore = Set<Int>()
        let compact = rows.map { $0.filter { !$0.isWhitespace } }
        for (i, s) in compact.enumerated() {
            if matches(s, identity) {
                ignore.insert(i)
                if matches(s, #"^[\p{Han}·]{2,5}[(（]?\d{6,14}[)）]?$"#) {
                    names.insert(String(s.prefix { !$0.isNumber && $0 != "(" && $0 != "（" }))
                }
            }
            if matches(s, #"^\d{7,14}$"#) {
                ignore.insert(i)
                if i > 0, matches(compact[i-1], #"^[\p{Han}·]{2,4}$"#),
                   !matches(compact[i-1], typePattern) {
                    names.insert(compact[i-1])
                    ignore.insert(i-1)
                }
            }
        }
        // Ignore runs of short detached digits amidst prose, while keeping
        // numbers on their own line directly under an option label.
        var p = 0
        while p < compact.count {
            let start = p
            while p < compact.count, matches(compact[p], #"^\d{1,4}$"#) { p += 1 }
            if p - start >= 3, start > 0, compact[start-1].count >= 6,
               matches(compact[start-1], #"\p{Han}"#), p < compact.count, matches(rows[p], option) {
                ignore.formUnion(start..<p)
            }
            if p == start { p += 1 }
        }
        var clean: [String] = []
        for i in rows.indices {
            let s = compact[i]
            if ignore.contains(i) || names.contains(s) || matches(s, noise) { continue }
            if matches(s, #"^\d{1,3}/\d{1,3}$"#), clean.isEmpty || !matches(clean.last ?? "", #"^[A-Ha-hＡ-Ｈ][.、．]?$"#) {
                continue
            }
            var line = rows[i]
            for regex in masks {
                line = regex.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
            }
            line = trim(line)
            if line.isEmpty || matches(line, #"^\d{7,14}$"#) { continue }
            clean.append(line)
        }
        rows = expandChoices(clean)
        guard !rows.isEmpty else { throw FilterIssue.empty }
        let scored = rows.firstIndex { matches($0, score) }
        let typed = rows.firstIndex { matches($0, typePattern) }
        let question = rows.firstIndex { matches($0, signal) }
        let firstA = rows.firstIndex { matches($0, option) && matches($0, #"^[AaＡ]"#) }
        let numbered = rows.firstIndex { matches($0, ordinal) }
        let evidence = [question, firstA].compactMap { $0 }.min() ?? rows.count
        let header = [scored, numbered, typed].compactMap { $0 }.filter { $0 <= evidence }.max()
        var start: Int
        if let header { start = header }
        else if let question {
            start = question
            if start > 0, rows[start-1].count >= 6,
               matches(rows[start-1], #"[，,；;：:]$"#), !matches(rows[start-1], footer) {
                start -= 1
            }
        } else if let firstA, firstA > 0 {
            start = firstA - 1
        } else { throw FilterIssue.noStem }

        let choiceType = rows.prefix(start+1).suffix(5).contains {
            matches($0, #"^[\[【（(]?(?:单项选择|多项选择|单选|多选|选择)题"#)
        }
        var stem = ""
        var options: [String] = []
        var labels: [Int] = []
        var duplicateLabel: Int?
        let letters = Array("ABCDEFGH")
        for (i, original) in rows.enumerated() where i >= start {
            if matches(original, footer) { break }
            if !stem.isEmpty, !options.isEmpty, matches(original, reviewAnswerFooter) { break }
            var line = original
            if i == start || stem.isEmpty {
                line = strip(line, score)
                line = strip(line, ordinal)
                line = strip(line, typePattern)
                line = strip(line, score)
                line = strip(line, ordinal)
                if line.isEmpty { continue }
            } else if matches(line, score) || matches(line, typePattern) ||
                        (!options.isEmpty && matches(line, ordinal) && matches(line, signal)) {
                break
            }
            if matches(line, option), let c = line.first,
               let at = letters.firstIndex(of: Character(String(c).folding(options: .widthInsensitive, locale: nil).uppercased())) {
                guard !stem.isEmpty else { throw FilterIssue.noStem }
                duplicateLabel = nil
                if at == 0, options.count >= 4, options.allSatisfy({ !$0.isEmpty }) { break }
                let body = strip(line, option)
                // Ignore only an exact nonempty duplicate, never relabel or guess.
                if let existing = labels.firstIndex(of: at), !body.isEmpty,
                   !options[existing].isEmpty, options[existing] == body {
                    duplicateLabel = at
                    continue
                }
                guard options.count < letters.count else { throw FilterIssue.tooLarge }
                if at == labels.last, options.last == "", !body.isEmpty {
                    options[options.count-1] = strip(line, option)
                    continue
                }
                guard partial || at == options.count else {
                    throw FilterIssue.gap(String(letters[options.count]), String(letters[at]))
                }
                labels.append(at)
                options.append(strip(line, option))
            } else if let duplicateLabel {
                // A new continuation after an echoed option is ambiguous: fail rather
                // than accidentally append it to the previously accepted option.
                throw FilterIssue.gap(String(letters[min(options.count, letters.count - 1)]), String(letters[duplicateLabel]))
            } else if options.isEmpty {
                stem = glue(stem, line)
            } else {
                let last = options.count - 1
                options[last] = glue(options[last], line)
            }
        }
        guard !stem.isEmpty, stem.contains(where: { $0.isLetter || $0.isNumber }) else { throw FilterIssue.noStem }
        if !partial, let at = options.firstIndex(of: "") { throw FilterIssue.blank(String(letters[labels[at]])) }
        guard options.isEmpty && !choiceType || (partial ? options.contains { !$0.isEmpty } : options.count >= 2)
        else { throw FilterIssue.missingOptions }
        let rendered = [stem] + options.enumerated().map { "\(letters[labels[$0.offset]]). \($0.element.isEmpty ? "□" : $0.element)" }
        let text = rendered.joined(separator: "\n")
        let squashed = text.filter { !$0.isWhitespace }
        guard text.count >= 4 else { throw FilterIssue.noStem }
        guard text.count <= 4000 else { throw FilterIssue.tooLarge }
        guard !matches(text, sensitive), !matches(squashed, sensitive) else { throw FilterIssue.sensitive }
        guard !terms.contains(where: { squashed.localizedCaseInsensitiveContains($0.filter { !$0.isWhitespace }) })
        else { throw FilterIssue.masked }
        return text
    }
}
