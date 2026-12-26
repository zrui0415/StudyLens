import Foundation
import CoreGraphics

let example = "单选练习  SL4702\n太阳系中最大的行星是哪个？\nA. 地球\nB. 木星\nC. 火星\nD. 金星"
precondition(Practice.matches(example))
precondition(!Practice.matches(example.replacingOccurrences(of: "SL4702", with: "")))
precondition(!Practice.matches(example.replacingOccurrences(of: "B. 木星", with: "B. 水星")))
precondition(!Practice.matches("SL4702"))
precondition(!Practice.matches(""))
print("Practice tests passed")

func rejects<T>(_ test: () throws -> T) {
    do { _ = try test(); fatalError("Unexpected acceptance") } catch {}
}
func mock(_ answer: String, finish: String = "stop") throws -> String {
    let text = try JSONSerialization.data(withJSONObject: ["answer": answer])
    let data = try JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": finish,
        "message": ["content": String(decoding: text, as: UTF8.self), "reasoning_content": "DO NOT SHOW"]]]])
    return try AnswerService.decode(data, status: 200)
}
let extracted = try ExerciseText.extract("12:12\n学习通\n\(example)\n下一题\n无关文字")
precondition(extracted.contains("木星") && !extracted.contains("无关") && !extracted.contains("学习通"))
for (exercise, expected) in [
    ("判断题 天空是蓝色的。", "天空是蓝色的。"),
    ("水的化学式是____。", "水的化学式是____。"),
    ("下列说法正确的是？\nA. 甲\nB. 乙", "下列说法正确的是？\nA. 甲\nB. 乙"),
    ("多选题\n字母有哪些？\nA. 文\nB. M\nC. K", "字母有哪些？\nA. 文\nB. M\nC. K")
] {
    let result = try ExerciseText.extract(exercise)
    precondition(result == expected, "Unexpected exercise output: \(result)")
}
// Synthetic layout regression. No personal data or captured frames are checked in.
let sampleOCR = """
12:34
0Il 5GA 88
L 12'34"
示例甲（0000000000）
2/60
答题卡
2020
2023
单选题
（共50题，50.0分）
F 标记
2.（1.0分）
关于地球和月球的关系，
下列哪项说法正确？（）
示例乙
00000000
A 地球是月球的
卫星
B
月球围绕地
球公转
C 月球是一颗恒星
106
12
303
D
两者质量相同
示例甲
0000000000
示例甲
"""
let cleanQuestion = """
关于地球和月球的关系，下列哪项说法正确？（）
A. 地球是月球的卫星
B. 月球围绕地球公转
C. 月球是一颗恒星
D. 两者质量相同
"""
let clean = try ExerciseText.extract(sampleOCR)
precondition(clean == cleanQuestion, "Unexpected layout: \(clean)")
let customRules = TextFilter(blocked: "示例水印\nABC.2\n[单位]")
let masked = try ExerciseText.extract(sampleOCR.replacingOccurrences(of: "地球的", with: "地示例 水印球的abc.2[单位]"), filter: customRules)
precondition(masked == cleanQuestion, "Custom literal masking failed")
let numbers = try ExerciseText.extract("单选题\nF 标记\n2.(1.0分)\n多少米？\nA\n20\nB\n204\nC\n207\nD\n2024\n下一题")
precondition(numbers == "多少米？\nA. 20\nB. 204\nC. 207\nD. 2024", "Numeric choices were lost")
let bodyCheck = try AnswerService.request(settings: AISettings(), key: "fixture-token", question: clean)
let packet = try JSONSerialization.jsonObject(with: bodyCheck.httpBody!) as! [String: Any]
let messages = packet["messages"] as! [[String: String]]
precondition(messages.last?["content"] == cleanQuestion)
rejects { try ExerciseText.extract("单选题\n（共50题，50.0分）\nF 标记") }
rejects { try ExerciseText.extract("单选题\n下面哪个正确？\nA. 第一项\nC. 第三项") }
rejects { try ExerciseText.extract("单选题\n下面哪个正确？\nA. 第一项\nB") }
let region = TextFilter(top: 20, bottom: 10, left: 5, right: 5).region
precondition(region == CGRect(x: 0.05, y: 0.1, width: 0.9, height: 0.7))
print("Layout, watermark, region and outbound message regression tests passed")

let expectedOptions = "请选择正确的选项？\nA. 甲\nB. 乙\nC. 丙\nD. 丁"
for variant in [
    "A甲\nB乙\nC丙\nD丁",
    "Ⓐ甲 Ⓑ乙 Ⓒ丙 Ⓓ丁",
    "（A）甲（B）乙（C）丙（D）丁",
    "Ａ．甲 Ｂ．乙 Ｃ．丙 Ｄ．丁",
    "A. 甲 B. 乙 C. 丙 D. 丁",
    "A\nA. 甲\nB\n乙\nC. 丙\nD丁"
] {
    let parsed = try ExerciseText.extract("单选题\n请选择正确的选项？\n" + variant)
    precondition(parsed == expectedOptions, "Choice variant mismatch: \(parsed)")
}
func failure(_ raw: String, _ expected: FilterIssue, filter: TextFilter = TextFilter(), passes: Int = 2) {
    var calls = 0
    var strict = filter
    strict.allowsPartial = false
    let outcome = ExerciseText.read(filter: strict) { _ in calls += 1; return raw }
    guard case .failure(let issue) = outcome else { fatalError("Partial or private content escaped") }
    precondition(issue == expected && calls == passes, "Unexpected issue \(issue) with \(calls) attempts")
}
failure("单选题\n请选择正确的选项？\nA. 甲\nC. 丙", .gap("B","C"))
failure("单选题\n请选择正确的选项？\nA. 甲\nB.", .blank("B"))
failure("单选题\n请选择正确的选项？", .missingOptions)
failure("现在没有题目", .noStem)
failure(" ", .empty)
failure("判断题\n验证码 123456 是否正确？", .sensitive, passes: 1)
failure(expectedOptions, .masked, filter: TextFilter(blocked: "B."), passes: 1)
let maskedChoices = TextFilter(blocked: "甲")
failure(expectedOptions, .masked, filter: maskedChoices, passes: 1)
var seen = [Bool]()
let recovered = ExerciseText.read(filter: TextFilter()) { correct in
    seen.append(correct)
    return correct ? "单选题\n请选择正确的选项？\nA. 甲\nC. 丙" : expectedOptions
}
let recoveredText = try recovered.get().question
precondition(recoveredText == expectedOptions && seen == [true, false])
seen = []
let firstRead = ExerciseText.read(filter: TextFilter()) { correct in
    seen.append(correct)
    return sampleOCR
}
let firstText = try firstRead.get().question
precondition(firstText == cleanQuestion && seen == [true])
print("Choice layout, specific diagnostics, privacy stops and same-frame retry tests passed")

let legacyFilter = Data(#"{"top":15,"bottom":10,"left":0,"right":0,"blocked":"甲\n乙","previewOnly":true}"#.utf8)
var migrated = try JSONDecoder().decode(TextFilter.self, from: legacyFilter)
precondition(migrated.allowsPartial && migrated.previewOnly && migrated.top == 15 && migrated.bottom == 10)
precondition(migrated.blocked == "甲\n乙")
migrated.allowsPartial = false
let savedFilter = try JSONDecoder().decode(TextFilter.self, from: JSONEncoder().encode(migrated))
precondition(savedFilter == migrated && !savedFilter.allowsPartial)

// Verify the exact user message, including headers, identity and footer removal.
let rawConflict = "12:34\n学习通\n示例人（0000000000）\n单选题\n\(expectedOptions)\n下一题\n无关文字"
for (blocked, redacted) in [("甲", "甲"), ("b.", "B.")] {
    let reading = try ExerciseText.read(filter: TextFilter(blocked: blocked)) { _ in rawConflict }.get()
    let expected = expectedOptions.replacingOccurrences(of: redacted, with: "□")
    precondition(reading.partial && reading.question == expected)
    let request = try AnswerService.request(settings: AISettings(), key: "fixture-token", question: reading.question)
    let packet = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    let turns = packet["messages"] as! [[String: String]]
    let inputs = turns.filter { $0["role"] == "user" }
    precondition(inputs.count == 1 && inputs.first?["content"] == expected)
}
let gapText = "请选择正确的选项？\nA. 甲\nC. 丙"
let gapRead = try ExerciseText.read(filter: TextFilter()) { _ in gapText }.get()
precondition(gapRead.partial && gapRead.question == gapText)
let blankRead = try ExerciseText.read(filter: TextFilter()) { _ in gapText + "\nD." }.get()
precondition(blankRead.partial && blankRead.question == gapText + "\nD. □")
for notification in ["验证码 123456", "验 证\n码 123456", "动态口令 123456", "短信密码 123456"] {
    let unsafeRead = ExerciseText.read(filter: TextFilter(blocked: "甲\n验证码")) { _ in gapText + "\n" + notification }
    guard case .failure(.sensitive) = unsafeRead else { fatalError("Privacy check skipped during fallback") }
}
let sensitiveOption = ExerciseText.read(filter: TextFilter()) { _ in gapText + "联系 user@example.com" }
guard case .failure(.sensitive) = sensitiveOption else { fatalError("Sensitive choice escaped") }
for question in [expectedOptions, expectedOptions + "\nE. 戊\nF. 己"] {
    let reading = try ExerciseText.read(filter: TextFilter()) { _ in question + "\nA\nB\nC\nD" }.get()
    precondition(!reading.partial && reading.question == question)
}

func box(_ text: String, _ x: CGFloat, _ y: CGFloat, alternatives: [String] = []) -> OCRBox {
    OCRBox(text: text, rect: CGRect(x: x, y: y, width: 0.1, height: 0.03), alternatives: alternatives)
}
let anchors = [box("C. 丙", 0.05, 0.4), box("请选择正确的选项？", 0.05, 0.9), box("A. 甲", 0.05, 0.8)]
let layout = anchors + [box("乙", 0.18, 0.6)]
let marker = box("B", 0.05, 0.6)
precondition(ChoiceLayout.render(anchors) == gapText)
precondition(ChoiceLayout.recover(layout, extra: [], expected: "B", found: "C") == nil)
precondition(ChoiceLayout.recover(anchors, extra: [marker], expected: "B", found: "C") == nil)
precondition(ChoiceLayout.recover(layout, extra: [box("B", 0.05, 0.7)], expected: "B", found: "C") == nil)
let repaired = try ExerciseText.read(filter: TextFilter(), repair: { expected, found in
    ChoiceLayout.recover(layout, extra: [marker], expected: expected, found: found)
}) { _ in ChoiceLayout.render(layout) }.get()
precondition(!repaired.partial && repaired.question == "请选择正确的选项？\nA. 甲\nB. 乙\nC. 丙")
let alternate = layout + [box("8", 0.05, 0.6, alternatives: ["B"])]
let fromAlternative = ChoiceLayout.recover(alternate, extra: [], expected: "B", found: "C")
let verifiedAlternative = try ExerciseText.extract(fromAlternative ?? "")
precondition(verifiedAlternative == repaired.question)
print("Layout and conflict tests passed")

rejects { try ExerciseText.extract("桌面\n备忘录\n照片") }
rejects { try ExerciseText.extract("单选题\n验证码 123456") }
rejects { try ExerciseText.extract("单选题\n API Key: example") }
var profile = AISettings()
let first = try AnswerService.request(settings: profile, key: "fixture-token", question: extracted)
precondition(first.url?.absoluteString == AISettings.deepURL)
precondition(first.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
let body = try JSONSerialization.jsonObject(with: first.httpBody!) as! [String:Any]
precondition((body["thinking"] as? [String:String])?["type"] == "disabled")
precondition(body["model"] as? String == "deepseek-flash")
precondition(!String(decoding: first.httpBody!, as: UTF8.self).contains("fixture-token"))
let primary = try profile.keyID()
profile.custom = true
profile.customURL = AISettings.deepURL
let separate = try profile.keyID()
precondition(primary != separate)
profile.customModel = "vendor/foo"
for url in ["https://example.com/v1/", "https://example.com/v1/chat/completions"] {
    profile.customURL = url
    let custom = try AnswerService.request(settings: profile, key: "test", question: "test")
    precondition(custom.url?.absoluteString == "https://example.com/v1/chat/completions")
    let json = try JSONSerialization.jsonObject(with: custom.httpBody!) as! [String:Any]
    precondition(json["thinking"] == nil && json["response_format"] == nil)
}
rejects { try AnswerService.request(settings: profile, key: "a\nb", question: "x") }
for url in ["http://example.com", "https://user:pw@example.com", "https://example.com?key=x", ""] {
    profile.customURL = url
    rejects { try profile.validate() }
}
for (example, desired) in [("b","B"),("C, A","AC"),("正确","√"),("错误","×"),("北京","北京"),("H₂O","H₂O")] {
    let value = try mock(example)
    precondition(value == desired)
}
for text in ["?", "B\n理由", "因为这些原因选择 B", "答案是：B", String(repeating: "字", count: 49)] {
    rejects { try mock(text) }
}
rejects { try mock("C", finish: "length") }
for status in [200,302,401,402,404,429,503] {
    rejects { try AnswerService.decode(Data(), status: status) }
}
print("Question filters, endpoints, request isolation and response tests passed")

let textReviewPreview = try TextReview.preview(AnswerService.probe, blocked: "")
precondition(textReviewPreview.contains("1 + 1"))
rejects { try TextReview.preview("验证码 123456\n" + AnswerService.probe, blocked: "") }
let textReviewRequest = try TextReview.request(settings: AISettings(), key: "fixture-token", question: textReviewPreview)
let textReviewPayload = try JSONSerialization.jsonObject(with: textReviewRequest.httpBody!) as! [String: Any]
let textReviewMessages = textReviewPayload["messages"] as! [[String:String]]
precondition(textReviewMessages[1]["content"] == textReviewPreview)
precondition(textReviewMessages[0]["content"]!.contains("复习"))
precondition(textReviewPayload["response_format"] == nil)
let textReviewData = try JSONSerialization.data(withJSONObject: ["choices":[["message":["content":"先理解题意，再复习相关知识。"], "finish_reason":"stop"]]])
let explanation = try TextReview.decode(textReviewData, status: 200)
precondition(explanation.contains("复习"))
rejects { try TextReview.decode(textReviewData, status: 401) }
print("Text import preview, review request and response tests passed")

let conciseQuestion = try TextReview.preview("简答题\n简述水的三种状态。", blocked: "")
precondition(conciseQuestion == "简述水的三种状态。")
precondition(textReviewMessages[0]["content"]!.contains("全部必要答题点"))
precondition(textReviewMessages[0]["content"]!.contains("不要主动换行"))
print("Concise short-answer review and one-question filtering tests passed")

precondition(TextReview.visibleFeedback("  简明复习答案  ") == "简明复习答案")
precondition(TextReview.visibleFeedback(String(repeating: "字", count: 300)).count == 300)
print("Live Activity feedback length tests passed")

let repeatedChoices = "单选题：1 + 1 等于多少？\nA. 1\nB. 2\nC. 3\nD. 4\nC. 3\nD. 4"
let deduplicated = try TextReview.preview(repeatedChoices, blocked: "")
precondition(deduplicated == textReviewPreview)
rejects { try TextReview.preview(AnswerService.probe + "\nC. 不同选项", blocked: "") }
rejects { try TextReview.preview(AnswerService.probe + "\nC. 3\n其他题目", blocked: "") }
rejects { try TextReview.preview("单选题：请选择？\nA. 甲\nC. 丙", blocked: "") }
print("Exact duplicate option tests passed; ambiguous and missing labels rejected")
// Completed-review answer summaries are separate from the question choices.
for footer in ["我的答案：\nB", "我的答案：B", "我 的 答 案：\n✔\nB",
               "正确答案：\nB", "我的作答\nB", "已选答案：\nB"] {
    let page = "考试详情\n6/44\n6.（单选题）\n" + expectedOptions + "\n" + footer + "\n上一题\n下一题"
    let preview = try TextReview.preview(page, blocked: "")
    precondition(preview == expectedOptions, "Review answer footer was not separated: \(preview)")
}
rejects { try TextReview.preview("单选题\n请选择？\nA. 甲\nC. 丙\n我的答案：\nA", blocked: "") }
rejects { try TextReview.preview("单选题\n请选择？\nA. 甲\nB.\n我的答案：\nA", blocked: "") }
rejects { try TextReview.preview(expectedOptions + "\nB. 不同选项\n我的答案：\nB", blocked: "") }
let fullFive = try TextReview.preview(expectedOptions + "\nE. 戊\n我的答案：\nB", blocked: "")
precondition(fullFive == expectedOptions + "\nE. 戊")
print("Completed-review answer footer regression tests passed")

precondition(TextReview.kind(raw: AnswerService.probe, question: textReviewPreview) == .choice)
precondition(TextReview.kind(raw: "填空题\n太阳从____升起", question: "太阳从____升起") == .fill)
precondition(TextReview.kind(raw: "简答题\n简述水的三种状态。", question: conciseQuestion) == .extended)
precondition(ReviewQuestionKind.choice.displaySeconds == 2 && ReviewQuestionKind.fill.displaySeconds == 2)
precondition(ReviewQuestionKind.extended.displaySeconds == nil)
let objectiveRequest = try TextReview.request(settings: AISettings(), key: "fixture-token", question: textReviewPreview, kind: .choice)
let obj = try JSONSerialization.jsonObject(with: objectiveRequest.httpBody!) as! [String: Any]
precondition((obj["messages"] as! [[String:String]])[0]["content"]!.contains("仅输出正确选项的字母"))
print("Question type and feedback display timing tests passed")

let judgmentRaw = "判断题\n水在标准大气压下的沸点为100摄氏度。"
let judgmentPreview = try TextReview.preview(judgmentRaw, blocked: "")
precondition(TextReview.kind(raw: judgmentRaw, question: judgmentPreview) == .judgment)
precondition(ReviewQuestionKind.judgment.displaySeconds == 2)
let judgmentRequest = try TextReview.request(settings: AISettings(), key: "fixture-token", question: judgmentPreview, kind: .judgment)
let judgmentPayload = try JSONSerialization.jsonObject(with: judgmentRequest.httpBody!) as! [String: Any]
precondition((judgmentPayload["messages"] as! [[String:String]])[0]["content"]!.contains("只输出 ✔️ 或 ✖️"))
print("Judgment question type, concise feedback and two-second policy tests passed")

for value in ["✔️", "√", "正确。", "true"] { precondition(TextReview.visibleFeedback(value, kind: .judgment) == "✔️") }
for value in ["✖️", "×", "错误。", "false"] { precondition(TextReview.visibleFeedback(value, kind: .judgment) == "✖️") }
precondition(TextReview.visibleFeedback("无法确定", kind: .judgment) == "?")
precondition(TextReview.visibleFeedback("正确或错误均有可能", kind: .judgment) == "?")
print("Judgment result symbol and uncertainty tests passed")

let paragraph = TextReview.visibleFeedback("导热快\n热量转移；\r\n温度仍相同", kind: .extended)
precondition(paragraph == "导热快；热量转移；温度仍相同")
precondition(!paragraph.contains(where: { $0.isNewline }))
precondition(TextReview.visibleFeedback("F=ma\n质量不变；\n加速度与合力成正比", kind: .extended) == "F=ma；质量不变；加速度与合力成正比")
precondition(TextReview.visibleFeedback(String(repeating: "字", count: 700), kind: .extended) == "答复过长，请缩小题目范围后重试")
print("One-paragraph concise answer and no silent clipping tests passed")


let tactileQuestion = "选择题？\nA. 甲\nB. 乙\nC. 丙\nD. 丁\nE. 戊"
func tactile(_ answer: String, _ kind: ReviewQuestionKind = .choice) -> StudyTactilePlan? {
    StudyTactilePlan.make(answer: answer, kind: kind, question: tactileQuestion, duration: 0.2, interval: 0.5)
}
precondition(tactile("A")?.groups == [1])
precondition(tactile("E")?.groups == [5])
precondition(tactile("D,A")?.groups == [1,4])
precondition(tactile("正确", .judgment)?.groups == [1])
precondition(tactile("错误", .judgment)?.groups == [2])
precondition(tactile("不确定", .judgment) == nil)
precondition(tactile("F") == nil && tactile("答案是：B") == nil && tactile("AA") == nil)
precondition(tactile("B", .fill) == nil && tactile("B", .extended) == nil)
let timings = tactile("D")!
precondition(timings.events.count == 4 && abs(timings.events[1] - 0.7) < 0.0001)
let grouped = tactile("A,C")!
precondition(grouped.shortcutWaits == [1.5, 0.5, 0.5, 0.1])
precondition(abs(grouped.events[1] - 1.7) < 0.0001)
print("Approved manual review tactile groups and adjustable timing tests passed")



let reviewCard = "考试详情\n6/10\n答题卡\n6.（单选题）\n示例题？\nA. 甲\nB. 乙\nC. 丙\nD. 丁\n我的答案：\n✔ B\n上一题\n下一题"
rejects { try TextReview.preview("交卷成功\n查看试卷详情", blocked: "") }
let normalizedReview = try TextReview.preview(reviewCard, blocked: "")
precondition(normalizedReview == "示例题？\nA. 甲\nB. 乙\nC. 丙\nD. 丁")
print("Completed review card acceptance and receipt non-submission tests passed")

// When tactile feedback is enabled, hide Dynamic Island answer display for non-extended questions
// while keeping extended (short-answer) questions on the original persistent island display.
precondition(TextReview.islandDisplay(kind: .choice, tactileEnabled: false) == .timed(seconds: 2))
precondition(TextReview.islandDisplay(kind: .judgment, tactileEnabled: false) == .timed(seconds: 2))
precondition(TextReview.islandDisplay(kind: .fill, tactileEnabled: false) == .timed(seconds: 2))
precondition(TextReview.islandDisplay(kind: .extended, tactileEnabled: false) == .persistent)
precondition(TextReview.islandDisplay(kind: .choice, tactileEnabled: true) == .hidden)
precondition(TextReview.islandDisplay(kind: .judgment, tactileEnabled: true) == .hidden)
precondition(TextReview.islandDisplay(kind: .fill, tactileEnabled: true) == .hidden)
precondition(TextReview.islandDisplay(kind: .extended, tactileEnabled: true) == .persistent)
print("Island display policy with tactile feedback toggle tests passed")
