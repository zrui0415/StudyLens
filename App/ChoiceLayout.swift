import Foundation
import CoreGraphics

// Vision supplies normalized, bottom-left-origin boxes. No frames are retained.
struct OCRBox {
    let text: String
    let rect: CGRect
    var alternatives: [String] = []
}

enum ChoiceLayout {
    private static func level(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.midY - b.midY) <= 0.55 * min(a.height, b.height)
    }

    static func ordered(_ boxes: [OCRBox]) -> [OCRBox] {
        let sorted = boxes.filter { !$0.text.isEmpty && !$0.rect.isEmpty }.sorted {
            $0.rect.midY == $1.rect.midY ? $0.rect.minX < $1.rect.minX : $0.rect.midY > $1.rect.midY
        }
        // Group against a fixed anchor instead of using a fuzzy/non-transitive sort.
        var rows: [[OCRBox]] = []
        for box in sorted {
            if let first = rows.last?.first, level(first.rect, box.rect) {
                rows[rows.count-1].append(box)
            } else { rows.append([box]) }
        }
        return rows.flatMap { $0.sorted { $0.rect.minX < $1.rect.minX } }
    }

    static func render(_ boxes: [OCRBox]) -> String {
        ordered(boxes).map(\.text).joined(separator: "\n")
    }

    private static func label(_ line: String) -> String? {
        let s = line.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespaces)
        guard let c = s.first, "ABCDEFGHabcdefgh".contains(c),
              s.range(of: #"^[a-hA-H](?:[.、:。)\s\p{Han}0-9]|$)"#, options: .regularExpression) != nil
        else { return nil }
        return String(c).uppercased()
    }

    // Resolve a single *interior* gap. The alternative OCR pass is evidence
    // for a marker only. Never copy its version of the question or choices.
    static func recover(_ boxes: [OCRBox], extra: [OCRBox], expected: String, found: String) -> String? {
        let letters = Array("ABCDEFGH").map(String.init)
        guard let index = letters.firstIndex(of: expected), index > 0, index+1 < letters.count,
              found == letters[index+1] else { return nil }
        let lines = ordered(boxes)
        let above = lines.filter { label($0.text) == letters[index-1] }
        let below = lines.filter { label($0.text) == found }
        guard above.count == 1, below.count == 1 else { return nil }
        let a = above[0].rect, c = below[0].rect
        let column = (a.minX+c.minX)/2
        let tolerance = max(0.014, min(0.04, max(a.height,c.height)))
        guard abs(a.minX-c.minX) <= tolerance, a.midY > c.midY else { return nil }

        func aligned(_ box: OCRBox) -> Bool {
            let r = box.rect
            return abs(r.minX-column) <= tolerance &&
                r.midY < a.midY - 0.7*a.height && r.midY > c.midY + 0.7*c.height
        }
        let evidence = extra.filter { aligned($0) && label($0.text) == expected } +
            lines.filter { box in
                aligned(box) && box.text.range(of: #"^[8８β][.、．:：)）\s]*(?:$|[\p{Han}])"#, options: .regularExpression) != nil &&
                box.alternatives.contains(where: { label($0) == expected })
            }
        guard let hit = evidence.first, evidence.allSatisfy({ level($0.rect, hit.rect) }) else { return nil }
        let row = lines.indices.filter { level(lines[$0].rect, hit.rect) }
        let sameColumn = row.filter { aligned(lines[$0]) }
        let body = row.filter { lines[$0].rect.minX > column + tolerance && label(lines[$0].text) == nil }
        var result = lines.map(\.text)
        if sameColumn.count == 1, let pos = sameColumn.first {
            let raw = lines[pos].text
            // 8 is both a real numeric answer and an OCR lookalike. Only
            // replace it when there is independent evidence at label position.
            guard expected == "B", raw.range(of: #"^[8８β](?=$|[\s.、．:：)）\p{Han}])"#, options: .regularExpression) != nil else { return nil }
            let rest = raw.replacingOccurrences(of: #"^[8８β]\s*[.、．:：)）]?\s*"#, with: "", options: .regularExpression)
            guard !rest.isEmpty || !body.isEmpty else { return nil }
            result[pos] = expected + ". " + rest
        } else if sameColumn.isEmpty, let pos = body.first {
            result.insert(expected + ".", at: pos)
        } else { return nil }
        return result.joined(separator: "\n")
    }
}
