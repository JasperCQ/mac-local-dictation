import Foundation

// Called on the main queue. Loading and inference use their own queue so neither
// can delay recording. An unavailable worker falls back to dictionary output.
final class TermProofreader {
    private let queue = DispatchQueue(label:"LocalDictation.proofread",qos:.userInitiated)
    private let pipe = LocalModelPipe()
    private var ready = false
    private var preparing = false

    func prepare() {
        guard !ready, !preparing else { return }
        preparing = true
        queue.async {
            let loaded: Bool
            do {
                try self.pipe.prepare(resource:"proofread", environment:"text-env",
                    model:"text-trial/Qwen3-4B-Instruct-2507-4bit")
                loaded = true
            } catch { loaded = false }
            DispatchQueue.main.async { self.preparing = false; self.ready = loaded }
        }
    }

    func correct(_ text: String, terms: String, completion: @escaping (String) -> Void) {
        guard ready, text.utf8.count <= 12000, text.utf8.contains(where:{ (65...90).contains($0) || (97...122).contains($0) }) else {
            completion(text); return
        }
        queue.async {
            do {
                let final = try self.pipe.request(["text":text, "terms":terms],timeout:1.2)
                DispatchQueue.main.async { completion(final) }
            } catch {
                self.pipe.close()
                DispatchQueue.main.async { self.ready = false; completion(text) }
            }
        }
    }
}
