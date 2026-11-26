import Cocoa
import Carbon.HIToolbox

/// Watches only the just-inserted draft, while the same editor remains focused.
/// Some editors hide their text from AX. There we learn a replacement only
/// after verifying that the selected word belongs to this dictation.
final class EditLearning {
    let focus: Focus
    let original: String
    let memory: TermMemory
    private let oldValue: String?
    private var prefix: String?, suffix: String?
    private var candidate: TermMemory.Entry?
    private var selection: String?
    private var replacement = ""
    private var timer: Timer?
    private var monitor: Any?
    private var ownClipboard: Int
    private var pendingCopy = false
    private var stopped = false
    private let start = ProcessInfo.processInfo.systemUptime

    init(_ focus: Focus, original: String, oldValue: String?, memory: TermMemory) {
        self.focus = focus; self.original = original; self.memory = memory; self.oldValue = oldValue
        ownClipboard = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval:0.15,repeats:true) { [weak self] _ in self?.poll() }
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.keyDown,.keyUp,.leftMouseDown,.leftMouseUp]) { [weak self] in self?.event($0) }
    }

    private func poll() {
        guard focus.stillFocused(), ProcessInfo.processInfo.systemUptime - start < 180 else { stop(); return }
        guard let oldValue, let value = focus.editorValue else { return }
        if let prefix, let suffix {
            guard !value.isEmpty, value.hasPrefix(prefix), value.hasSuffix(suffix),
                  value.count >= prefix.count + suffix.count else { stop(); return }
            let edited = String(value.dropFirst(prefix.count).dropLast(suffix.count))
            candidate = TermMemory.change(from:original,to:edited)
        } else if let range = value.range(of:original) {
            let pre = String(value[..<range.lowerBound]), post = String(value[range.upperBound...])
            if oldValue.hasPrefix(pre), oldValue.hasSuffix(post), pre.count + post.count <= oldValue.count {
                prefix = pre; suffix = post
            }
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        timer?.invalidate(); timer = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if let candidate { memory.remember(candidate.heard,candidate.written) }
        saveReplacement()
    }

    private func saveReplacement() {
        if let selection { memory.remember(selection,replacement) }
        selection = nil; replacement = ""
    }

    func finishBeforeDictation() {
        poll()
        stop()
    }

    private func event(_ e: NSEvent) {
        guard !stopped, focus.stillFocused() else { stop(); return }
        if prefix != nil {
            if e.type == .keyDown, [kVK_Return,kVK_Tab].contains(Int(e.keyCode)) { poll() }
            return
        }
        if e.type == .leftMouseDown { saveReplacement(); return }
        if e.type == .leftMouseUp {
            if e.clickCount == 2 { readSelection() }
            return
        }
        let key = Int(e.keyCode), flags = e.modifierFlags
        if e.type == .keyUp {
            if (flags.contains(.shift) && [kVK_LeftArrow,kVK_RightArrow].contains(key)) ||
                (key == kVK_ANSI_A && flags.contains(.command)) { readSelection() }
            return
        }
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == 0x44494354 { return }
        guard selection != nil else { return }
        if key == kVK_Delete {
            if !replacement.isEmpty { replacement.removeLast() }
            return
        }
        if key == kVK_ANSI_V && flags.contains(.command) {
            let pasted = NSPasteboard.general.string(forType:.string) ?? ""
            if TermMemory.english(pasted) { replacement = pasted }
            saveReplacement()
            return
        }
        guard flags.intersection([.command,.control,.option]).isEmpty,
              let text = e.characters, !text.isEmpty, text.allSatisfy(TermMemory.asciiWord),
              replacement.count + text.count <= 40 else { saveReplacement(); return }
        let input = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let type = TISGetInputSourceProperty(input,kTISPropertyInputSourceType),
              Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() as String == kTISTypeKeyboardLayout as String else {
            selection = nil; replacement = ""; return
        }
        replacement += text
    }

    private func readSelection() {
        saveReplacement()
        selection = selectedDraftWord()
    }

    func selectedDraftWord() -> String? {
        guard focus.stillFocused() else { return nil }
        func draftWord(_ word: String?) -> String? {
            guard let word else { return nil }
            if TermMemory.english(word) {
                let pattern = "(?<![A-Za-z0-9_])" + NSRegularExpression.escapedPattern(for:word) + "(?![A-Za-z0-9_])"
                return original.range(of:pattern,options:.regularExpression) == nil ? nil : word
            }
            guard word.range(of:#"^[\p{Han}]{2,8}$"#,options:.regularExpression) != nil else { return nil }
            return original.contains(word) ? word : nil
        }
        if let word = focus.selectedWord, !word.isEmpty { return draftWord(word) }
        let pb = NSPasteboard.general
        // Only borrow the pasteboard while it still contains our own paste.
        guard !pendingCopy, pb.changeCount == ownClipboard, pb.string(forType:.string) == original else { return nil }
        pendingCopy = true
        let serial = pb.changeCount
        for down in [true,false] {
            let event = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_C),keyDown:down)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData,value:0x44494354)
            event?.postToPid(focus.pid)
        }
        // Wait for the target's Copy handler before the next human keystroke.
        for _ in 0..<16 {
            if pb.changeCount != serial { break }
            Thread.sleep(forTimeInterval:0.003)
        }
        defer { pendingCopy = false }
        let copied = pb.changeCount
        if copied != serial, let word = pb.string(forType:.string), pb.changeCount == copied {
            guard focus.stillFocused() else { return nil }
            pb.clearContents(); pb.setString(original,forType:.string)
            ownClipboard = pb.changeCount
            return draftWord(word)
        }
        return nil
    }
    deinit {
        timer?.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
