import Foundation

enum Practice {
    static let title = "太阳系中最大的行星是哪个？"
    static let choices = ["地球", "木星", "火星", "金星"]
    static func matches(_ text: String) -> Bool {
        let compact = text.uppercased().filter { $0.isLetter || $0.isNumber }
        guard compact.contains("SL4702"), compact.contains("太阳系中最大的行星") else { return false }
        return zip(["A", "B", "C", "D"], choices).allSatisfy { compact.contains($0.0 + $0.1) }
    }
}
