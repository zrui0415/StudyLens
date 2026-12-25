import Foundation
import CoreMedia
import ScreenCaptureKit
import Vision

// This gate holds only a request token. The pixel buffer lives on the stream
// callback stack during a single synchronous Vision request, never in UI state.
final class FrameReader: NSObject, SCStreamOutput {
    private let lock = NSLock()
    private var request: UUID?
    let queue = DispatchQueue(label: "StudyLens.frame", qos: .userInitiated)
    let deliver: (UUID, String?) -> Void

    init(deliver: @escaping (UUID, String?) -> Void) {
        self.deliver = deliver
    }

    func arm(_ id: UUID?) {
        lock.lock()
        request = id
        lock.unlock()
    }

    private func claim() -> UUID? {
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
              let token = claim() else { return }
        autoreleasepool {
            let task = VNRecognizeTextRequest()
            task.recognitionLevel = .accurate
            task.recognitionLanguages = ["zh-Hans", "en-US"]
            task.usesLanguageCorrection = true
            do {
                let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: .up, options: [:])
                try handler.perform([task])
                let lines = (task.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                deliver(token, lines.joined(separator: "\n"))
            } catch {
                deliver(token, nil)
            }
        }
    }
}
