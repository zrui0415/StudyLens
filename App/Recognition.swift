import Foundation
import CoreGraphics
import CoreMedia
import ScreenCaptureKit
import Vision

// This gate holds only a request token. The pixel buffer lives on the stream
// callback stack during a single synchronous Vision request, never in UI state.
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
            let result = ExerciseText.read(filter: filter) { correction in
                guard current(token) else { throw CancellationError() }
                let task = VNRecognizeTextRequest()
                task.regionOfInterest = filter.region
                task.recognitionLevel = .accurate
                task.recognitionLanguages = ["zh-Hans", "en-US"]
                task.usesLanguageCorrection = correction
                let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: .up, options: [:])
                try handler.perform([task])
                let lines = (task.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                return lines.joined(separator: "\n")
            }
            if current(token) { deliver(token, result) }
        }
    }
}
