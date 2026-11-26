import Foundation

// State belongs to the main queue. At most one decode is in flight; newer audio
// accumulates while it runs. Only the current session's completion can commit.
final class LiveSession {
    let decoder: Transcriber
    let worker: DispatchQueue
    let preview: (String) -> Void
    let completion: (Result<String, Error>) -> Void
    private var audio: [Float] = []
    private var stable = ""
    private var attempted = 0
    private var boundary: Int?
    private var lastVoice = 0
    private var busy = false
    private var finishing = false
    private var cancelled = false

    init(_ decoder: Transcriber, _ worker: DispatchQueue, preview: @escaping (String) -> Void,
         completion: @escaping (Result<String, Error>) -> Void) {
        self.decoder = decoder; self.worker = worker; self.preview = preview; self.completion = completion
    }

    func append(_ chunk: [Float]) {
        guard !cancelled, !finishing, !chunk.isEmpty else { return }
        let voiced = chunk.reduce(Float(0)) { $0 + $1 * $1 } > Float(chunk.count) * 0.000004
        if !voiced && audio.isEmpty { return }
        audio.append(contentsOf: chunk)
        if voiced { lastVoice = audio.count }
        if boundary == nil, audio.count >= 384_000 || (audio.count >= 192_000 && audio.count - lastVoice > 4800) {
            boundary = audio.count
        }
        pump()
    }

    func finish() { finishing = true; pump() }
    func cancel() { cancelled = true }

    private func pump() {
        guard !cancelled, !busy else { return }
        let end = boundary ?? audio.count
        if finishing && lastVoice == 0 && boundary == nil {
            deliver(stable); return
        }
        guard finishing || boundary != nil || (end - attempted >= 9600 && lastVoice > attempted) else { return }
        let seal = boundary != nil
        let final = finishing && !seal
        let snapshot = Array(audio.prefix(end))
        attempted = end
        busy = true
        worker.async {
            let result = Result { try self.decoder.run(snapshot) }
            DispatchQueue.main.async {
                self.busy = false
                guard !self.cancelled else { return }
                switch result {
                case .success(let text):
                    if final { self.deliver(self.stable + text); return }
                    if seal {
                        self.stable += text
                        self.audio.removeFirst(end)
                        self.lastVoice = max(0, self.lastVoice - end)
                        if self.lastVoice == 0 { self.audio.removeAll(keepingCapacity: true) }
                        self.attempted = 0
                        self.boundary = nil
                        self.preview(self.stable)
                    } else {
                        let draft = String(text.reversed().drop(while:{ "。，、,.！？!?".contains($0) }).reversed())
                        if !draft.isEmpty { self.preview(self.stable + draft) }
                    }
                    self.pump()
                case .failure(let error):
                    self.cancelled = true
                    self.completion(.failure(error))
                }
            }
        }
    }

    private func deliver(_ text: String) {
        cancelled = true
        completion(text.isEmpty ? .failure(DictationError("没有识别到语音")) : .success(text))
    }
}
