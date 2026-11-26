import Foundation

@main struct TermMemoryTests {
    static func main() {
        let name = "DictationTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName:name)!
        defer { prefs.removePersistentDomain(forName:name) }
        let memory = TermMemory(prefs)
        let change = TermMemory.change(from:"请打开READM继续",to:"请打开README继续")
        precondition(change == .init(heard:"READM",written:"README"))
        memory.remember("READM","README")
        precondition(TermMemory(prefs).corrected("READM、readm、READM_more") == "README、README、READM_more")
        memory.remember("README","ReadMe")
        precondition(memory.corrected("READM 和 README") == "ReadMe 和 ReadMe")
        precondition(memory.hints.contains("ReadMe"))
        precondition(TermMemory.change(from:"今天下雨。",to:"明天开会。") == nil)
        precondition(memory.corrected("这句话漏掉了一个词。") == "这句话漏掉了一个词。")
        print("改词、重启、边界、再次改词和漏词检查通过")
    }
}
