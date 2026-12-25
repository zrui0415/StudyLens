import Foundation

let example = "单选练习  SL4702\n太阳系中最大的行星是哪个？\nA. 地球\nB. 木星\nC. 火星\nD. 金星"
precondition(Practice.matches(example))
precondition(!Practice.matches(example.replacingOccurrences(of: "SL4702", with: "")))
precondition(!Practice.matches(example.replacingOccurrences(of: "B. 木星", with: "B. 水星")))
precondition(!Practice.matches("SL4702"))
precondition(!Practice.matches(""))
print("Practice tests passed")
