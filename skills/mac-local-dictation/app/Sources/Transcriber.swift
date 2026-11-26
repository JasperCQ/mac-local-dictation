import Foundation
import Darwin

struct DictationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class Transcriber {
    private let pipe = LocalModelPipe()
    var terms = ""

    func prepare() throws {
        try pipe.prepare(resource:"recognize", environment:"asr-env", model:"qwen3-asr-0.6b-4bit")
    }

    func run(_ samples: [Float]) throws -> String {
        try prepare()
        do {
            let pcm = samples.withUnsafeBytes { Data($0).base64EncodedString() }
            let text = try pipe.request(["pcm":pcm, "terms":terms], timeout:20)
            return text.applyingTransform(StringTransform("Traditional-Simplified"), reverse:false) ?? text
        } catch { pipe.close(); throw error }
    }

    func close() { pipe.close() }
}
