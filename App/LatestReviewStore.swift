import Foundation

@MainActor
enum LatestReviewStore {
    private static func location() throws -> URL {
        let fm = FileManager.default
        let directory = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                   appropriateFor: nil, create: true).appendingPathComponent("LatestReview", isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var protected = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protected.setResourceValues(values)
        return protected.appendingPathComponent("answer.txt")
    }
    static func save(_ answer: String) throws {
        try Data(answer.utf8).write(to: location(), options: [.atomic, .completeFileProtection])
    }
    static func load() throws -> String {
        let file = try location()
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8)
    }
    static func clear() throws {
        let file = try location()
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }
}