import Foundation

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
for exercise in ["判断题 天空是蓝色的。", "水的化学式是____。", "下列说法正确的是？\nA. 甲\nB. 乙", "多选题\n字母有哪些？\nA. 文\nB. M\nC. K"] {
    let result = try ExerciseText.extract(exercise)
    precondition(result == exercise)
}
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
