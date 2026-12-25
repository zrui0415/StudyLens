import Foundation
import CoreGraphics

struct TextFilter: Codable, Equatable {
    var top = 6
    var bottom = 3
    var left = 0
    var right = 0
    var blocked = ""
    var previewOnly = false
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

// Filter within the OCR region. Do not fall back to raw OCR when parsing fails.
enum ExerciseText {
    private static let typePattern = #"^[\[【(（]?(?:单项选择|多项选择|单选|多选|判断|填空|选择)题[\]】)）]?\s*[:：]?\s*"#
    private static let score = #"^(?:第\s*)?\d{1,3}\s*(?:[.、．)）题]|题[.、．]?)?\s*[（(]\s*\d+(?:[.．]\d+)?\s*分\s*[）)]\s*"#
    private static let ordinal = #"^(?:第\s*\d{1,3}\s*题|\d{1,3}\s*[.、．)）](?!\d))\s*"#
    private static let option = #"^[A-Ha-hＡ-Ｈ](?:\s*[\.、．:：)）]\s*|\s+|$)"#
    private static let signal = #"[？?]|_{2,}|[（(]\s*[)）]|下列|以下哪|是否正确|正确的是|错误的是|哪一项"#
    private static let footer = #"^(?:上一题|下一题|提交答案|交卷|确认提交|答案解析|参考答案|识别一次|结束共享|查看解析|返回首页|收藏本题|答题卡|提交试卷|暂存答案|本地样题)"#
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

    static func extract(_ raw: String, filter: TextFilter = TextFilter()) throws -> String {
        guard raw.count <= 24000 else { throw AnswerError.noQuestion }
        let terms = filter.terms
        let masks = terms.map { term in
            term.filter { !$0.isWhitespace }.map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: #"\s*"#)
        }.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
        var rows = raw.components(separatedBy: .newlines).map(trim).filter { !$0.isEmpty }
        guard rows.count <= 400 else { throw AnswerError.noQuestion }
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
        rows = clean
        guard !rows.isEmpty else { throw AnswerError.noQuestion }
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
        } else { throw AnswerError.noQuestion }

        let choiceType = rows.prefix(start+1).suffix(5).contains {
            matches($0, #"^[\[【（(]?(?:单项选择|多项选择|单选|多选|选择)题"#)
        }
        var stem = ""
        var options: [String] = []
        let letters = Array("ABCDEFGH")
        for (i, original) in rows.enumerated() where i >= start {
            if matches(original, footer) { break }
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
                guard at == options.count, !stem.isEmpty else { throw AnswerError.noQuestion }
                options.append(strip(line, option))
            } else if options.isEmpty {
                stem = glue(stem, line)
            } else {
                let last = options.count - 1
                options[last] = glue(options[last], line)
            }
        }
        guard !stem.isEmpty, stem.contains(where: { $0.isLetter || $0.isNumber }),
              (options.isEmpty && !choiceType || options.count >= 2),
              options.allSatisfy({ !$0.isEmpty }) else { throw AnswerError.noQuestion }
        let rendered = [stem] + options.enumerated().map { "\(letters[$0.offset]). \($0.element)" }
        let text = rendered.joined(separator: "\n")
        let squashed = text.filter { !$0.isWhitespace }
        guard (4...4000).contains(text.count), !matches(text, sensitive), !matches(squashed, sensitive),
              !terms.contains(where: { squashed.localizedCaseInsensitiveContains($0.filter { !$0.isWhitespace }) })
        else { throw AnswerError.noQuestion }
        return text
    }
}
