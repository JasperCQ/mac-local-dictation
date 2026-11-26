import AudioToolbox
import Foundation

final class Microphone {
    private var queue: AudioQueueRef?
    private let capture = DispatchQueue(label: "LocalDictation.capture")

    func start(receive: @escaping ([Float]) -> Void) throws {
        var format = AudioStreamBasicDescription(mSampleRate: 16_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1,
            mBitsPerChannel: 32, mReserved: 0)
        let result = AudioQueueNewInputWithDispatchQueue(&queue, &format, 0, capture) { queue, buffer, _, _, _ in
            let count = Int(buffer.pointee.mAudioDataByteSize) / 4
            if count > 0 {
                let values = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
                receive(Array(UnsafeBufferPointer(start: values, count: count)))
            }
            AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
        }
        guard result == noErr, let queue else { throw DictationError("无法打开麦克风（\(result)）") }
        for _ in 0..<3 {
            var buffer: AudioQueueBufferRef?
            guard AudioQueueAllocateBuffer(queue, 3200, &buffer) == noErr, let buffer,
                  AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == noErr else {
                stop(); throw DictationError("麦克风缓冲区初始化失败")
            }
        }
        let status = AudioQueueStart(queue, nil)
        guard status == noErr else { stop(); throw DictationError("麦克风启动失败（\(status)）") }
    }

    func stop() {
        if let queue {
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
            self.queue = nil
        }
    }
    deinit { stop() }
}
