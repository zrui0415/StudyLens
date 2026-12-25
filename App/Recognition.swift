import Foundation
import CoreGraphics
import CoreMedia
import ScreenCaptureKit
import Vision

// This gate holds only a request token. The pixel buffer lives on the stream
// callback stack during synchronous Vision passes, never in UI state.
final class FrameReader: NSObject, SCStreamOutput {
    private let lock = NSLock()
    private var request: (UUID, TextFilter)?
    private var active: UUID?
    let queue = DispatchQueue(label: "StudyLens.frame", qos: .userInitiated)
    let deliver: (UUID, Result<Reading, FilterIssue>) -> Void

    init(deliver: @escaping (UUID, Result<Reading, FilterIssue>) -> Void) {
        self.deliver = deliver
    }

    func arm(_ id: UUID?, filter: TextFilter = TextFilter()) {
        lock.lock()
        active = id
        request = id.map { ($0, filter) }
        lock.unlock()
    }

    private func current(_ token: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active == token
    }
    private func claim() -> (UUID, TextFilter)? {
        lock.lock()
        defer { lock.unlock() }
        let token = request
        request = nil
        return token
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer),
              let image = CMSampleBufferGetImageBuffer(sampleBuffer),
              let (token, filter) = claim() else { return }
        autoreleasepool {
            func boxes(correction: Bool, english: Bool = false) throws -> [OCRBox] {
                guard self.current(token) else { throw CancellationError() }
                let task = VNRecognizeTextRequest()
                task.regionOfInterest = filter.region
                task.recognitionLevel = .accurate
                task.recognitionLanguages = english ? ["en-US"] : ["zh-Hans", "en-US"]
                task.usesLanguageCorrection = correction
                let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: .up, options: [:])
                try handler.perform([task])
                return (task.results ?? []).compactMap { observation -> OCRBox? in
                    let candidates = observation.topCandidates(3)
                    guard let first = candidates.first else { return nil }
                    return OCRBox(text: first.string, rect: observation.boundingBox,
                                  alternatives: candidates.dropFirst().map(\.string))
                }
            }
            var firstPass: [OCRBox] = []
            let result = ExerciseText.read(filter: filter, repair: { expected, found in
                if let text = ChoiceLayout.recover(firstPass, extra: [], expected: expected, found: found) {
                    return text
                }
                guard let extra = try? boxes(correction: false, english: true) else { return nil }
                return ChoiceLayout.recover(firstPass, extra: extra, expected: expected, found: found)
            }) { correction in
                let lines = try boxes(correction: correction)
                if firstPass.isEmpty { firstPass = lines }
                return ChoiceLayout.render(lines)
            }
            if current(token) { deliver(token, result) }
        }
    }
}
