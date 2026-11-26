import Foundation
import Darwin

// Each model has a private process and a serial owner queue.
final class LocalModelPipe {
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    var isRunning: Bool { process?.isRunning == true }

    func prepare(resource: String, environment: String, model: String) throws {
        if process?.isRunning == true { return }
        close()
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LocalDictation")
        guard let script = Bundle.main.url(forResource:resource, withExtension:"py") else {
            throw DictationError("缺少听写程序资源")
        }
        let child = Process(), stdin = Pipe(), stdout = Pipe()
        child.executableURL = root.appendingPathComponent(environment + "/bin/python")
        child.arguments = ["-I", "-u", script.path, root.appendingPathComponent(model).path]
        child.environment = ProcessInfo.processInfo.environment.merging(["HF_HUB_OFFLINE":"1"]) { _,new in new }
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
        try child.run()
        process = child
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        do {
            guard try response(timeout:45)["ready"] as? Bool == true else { throw DictationError("本地模型未就绪") }
        } catch { close(); throw error }
    }

    func request(_ fields: [String:Any], timeout: TimeInterval) throws -> String {
        guard let input, isRunning else { throw DictationError("本地模型未就绪") }
        var data = try JSONSerialization.data(withJSONObject:fields)
        data.append(10)
        try input.write(contentsOf:data)
        guard let text = try response(timeout:timeout)["text"] as? String else { throw DictationError("模型结果无效") }
        return text
    }

    private func response(timeout: TimeInterval) throws -> [String:Any] {
        guard let output else { throw DictationError("识别进程已关闭") }
        let until = ProcessInfo.processInfo.systemUptime + timeout
        var bytes = Data()
        while bytes.count < 65536 {
            var fd = pollfd(fd:output.fileDescriptor, events:Int16(POLLIN), revents:0)
            let remaining = max(0, until - ProcessInfo.processInfo.systemUptime)
            let status = poll(&fd, 1, Int32(remaining * 1000))
            if status < 0 && errno == EINTR { continue }
            var part = [UInt8](repeating:0,count:4096)
            let count = status > 0 ? Darwin.read(fd.fd, &part, part.count) : 0
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else {
                throw DictationError("本地 Qwen 模型未响应，请检查安装后重试")
            }
            bytes.append(contentsOf:part.prefix(count))
            if bytes.last == 10 {
                guard let result = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { break }
                if let error = result["error"] as? String { throw DictationError("本地识别失败 · " + error) }
                return result
            }
        }
        throw DictationError("识别进程返回异常")
    }

    func close() {
        try? input?.close()
        if let process, process.isRunning { process.terminate() }
        try? output?.close()
        input = nil; output = nil; process = nil
    }
}
