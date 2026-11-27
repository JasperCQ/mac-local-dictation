import Cocoa
import AVFoundation
import Carbon.HIToolbox

final class DictationApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    enum Phase { case idle, permission, recording, finishing, retry }
    var phase = Phase.idle
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let message = NSMenuItem()
    let permission = NSMenuItem(title:"",action:#selector(authorize),keyEquivalent:"")
    let microphoneStatus = NSMenuItem()
    let copyResult = NSMenuItem(title:"复制最近一次听写",action:#selector(copyLast),keyEquivalent:"")
    let fixWord = NSMenuItem(title:"更正选中的词…",action:#selector(correctSelection),keyEquivalent:"")
    let discard = NSMenuItem(title:"丢弃待写入草稿",action:#selector(cancel),keyEquivalent:"")
    let worker = DispatchQueue(label:"LocalDictation.decode",qos:.userInitiated)
    let proofreader = TermProofreader()
    let decoder = Transcriber()
    let terms = TermMemory()
    var learning: EditLearning?
    let preview = DraftPreview()
    let mic = Microphone()
    var shortcut: RightOptionShortcut?
    var escape: EventHotKeyRef?
    var session: LiveSession?
    var target: Focus?
    var watch: WindowWatch?
    var inputMonitor: Any?
    var lastText = ""
    var foregroundObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        message.isEnabled = false
        menu.addItem(message)
        menu.addItem(.separator())
        for entry in [permission, microphoneStatus, fixWord, copyResult, discard] { entry.target = self; menu.addItem(entry) }
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出听写", action:#selector(NSApplication.terminate(_:)), keyEquivalent:"q")
        item.menu = menu
        menuWillOpen(menu)
        status("听写","右 Option 实时听写 · 再按写入 · Esc 取消")
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                    nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr, key.signature == 0x44544354 else { return OSStatus(eventNotHandledErr) }
            let app = Unmanaged<DictationApp>.fromOpaque(context).takeUnretainedValue()
            guard key.id == 2 else { return OSStatus(eventNotHandledErr) }
            app.cancel()
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),nil)
        shortcut = RightOptionShortcut { [weak self] in self?.toggle() }
        if installed != noErr { status("听写","Esc 取消不可用，请重新打开听写") }
        worker.async { try? self.decoder.prepare() }
        proofreader.prepare()
    }

    func menuWillOpen(_ menu: NSMenu) {
        let granted = AXIsProcessTrusted()
        permission.title = granted ? "自动写入已授权" : "授权自动写入…"
        permission.isEnabled = !granted
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: microphoneStatus.title = "麦克风已授权"
        case .notDetermined: microphoneStatus.title = "麦克风待授权 · 首次听写时请求"
        default: microphoneStatus.title = "麦克风未获准 · 请检查系统设置"
        }
        microphoneStatus.isEnabled = false
        fixWord.isEnabled = phase == .idle && learning != nil
        discard.isHidden = phase != .retry
        copyResult.isEnabled = !lastText.isEmpty
    }

    func status(_ title:String,_ detail:String) {
        item.button?.title = title
        item.button?.toolTip = detail
        message.title = detail
    }

    @objc func authorize() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([key:true] as CFDictionary) {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    @objc func copyLast() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastText,forType:.string)
    }

    @objc func correctSelection() {
        guard let edit = learning, let word = edit.selectedDraftWord(),
              let host = NSRunningApplication(processIdentifier:edit.focus.pid) else {
            status("请先选词","在刚写入的听写里选中一个错词，再打开更正"); return
        }
        edit.stop()
        let alert = NSAlert()
        alert.messageText = "更正“" + word + "”"
        alert.informativeText = "输入正确拼法。这次会替换选词，以后听写也会记住。"
        let field = NSTextField(frame:NSRect(x:0,y:0,width:270,height:24))
        field.stringValue = word
        alert.accessoryView = field
        alert.addButton(withTitle:"替换并记住")
        alert.addButton(withTitle:"取消")
        NSApp.activate(ignoringOtherApps:true)
        alert.window.initialFirstResponder = field
        let accepted = alert.runModal() == .alertFirstButtonReturn
        let replacement = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        host.activate(options:[])
        guard accepted else { return }
        guard TermMemory.permitted(word,replacement) else {
            status("听写","请输入英文术语或同音中文词"); return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
            guard let self, edit.selectedDraftWord() == word, edit.focus.insert(replacement) else {
                self?.status("更正未写入","原选区已变化，请重新选词"); return
            }
            self.terms.remember(word,replacement)
            self.status("听写","已记住 " + word + " → " + replacement)
        }
    }

    func toggle() {
        switch phase {
        case .permission,.finishing: return
        case .recording: stopRecording()
        case .retry:
            guard AXIsProcessTrusted() else { beginDictation(); return }
            if insert(lastText, into:Focus.current()) { finished() }
            else { status("待写入","点进输入框，再按 右 Option 重试") }
        case .idle:
            beginDictation()
        }
    }

    func beginDictation() {
        learning?.finishBeforeDictation(); learning = nil
        proofreader.prepare()
        let hints = terms.hints
        worker.async { self.decoder.terms = hints }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: startRecording()
        case .notDetermined:
            phase = .permission
            AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async {
                self.phase = .idle
                self.status(granted ? "听写" : "麦克风未授权",granted ? "回到输入框按 右 Option" : "请在系统设置中允许使用麦克风")
            }}
        default: status("麦克风未授权","请在系统设置中允许使用麦克风")
        }
    }

    func startRecording() {
        guard !IsSecureEventInputEnabled() else { status("听写","请离开安全输入区域"); return }
        let previewOnly = !AXIsProcessTrusted()
        let focus = Focus.current()
        guard previewOnly || focus != nil else { status("请选择输入框","点进输入框，再按 右 Option"); return }
        guard let host = NSWorkspace.shared.frontmostApplication else { return }
        let anchor = focus?.anchor ?? CGEvent(source:nil)?.location ?? .zero
        target = focus
        let live = LiveSession(decoder,worker,preview:{ [weak self] text in
            guard let self else { return }
            if previewOnly && self.phase == .recording { self.preview.show(text,at:anchor) }
            else if let focus = self.target, focus.stillFocused() { self.preview.show(text,at:focus.anchor) }
            else { self.lostTarget() }
        },completion:{ [weak self] result in self?.complete(result) })
        session = live
        phase = .recording
        if let focus { watch = WindowWatch(pid:focus.pid) { [weak self] in self?.lostTarget() } }
        foregroundObserver = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,
            object:nil,queue:.main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.processIdentifier != host.processIdentifier { self?.lostTarget() }
        }
        if !previewOnly {
            inputMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.keyDown]) { [weak self] event in
                if event.type == .keyDown && event.keyCode == UInt16(kVK_Escape) { return }
                self?.lostTarget()
            }
        }
        RegisterEventHotKey(UInt32(kVK_Escape),0,EventHotKeyID(signature:0x44544354,id:2),GetApplicationEventTarget(),0,&escape)
        do {
            try mic.start { samples in DispatchQueue.main.async { live.append(samples) } }
            preview.show("",at:anchor)
            status("● 听写中",previewOnly ? "实时预览 · 自动写入待授权" : "右 Option 写入 · Esc 取消")
        } catch { complete(.failure(error)) }
    }

    func lostTarget() {
        guard phase == .recording || phase == .finishing else { return }
        target = nil
        preview.hide()
        if phase == .recording { stopRecording() }
    }

    func stopRecording() {
        guard phase == .recording else { return }
        phase = .finishing
        status("定稿中…","正在确认最后几个字")
        mic.stop()
        let live = session
        DispatchQueue.main.async { live?.finish() }
    }

    func complete(_ result: Result<String,Error>) {
        switch result {
        case .success(let text):
            guard let live = session else { return }
            proofreader.correct(terms.corrected(text), terms:terms.hints) { [weak self, weak live] final in
                guard let self, let live, self.session === live, self.phase == .finishing else { return }
                let original = self.target
                self.cleanup()
                self.lastText = final
                if self.insert(final, into:original) { self.finished() }
                else {
                    self.phase = .retry
                    self.status("待写入", AXIsProcessTrusted() ? "重新点进输入框，按 右 Option 写入草稿" : "草稿已保留 · 授权后按 右 Option 写入")
                }
            }
        case .failure(let error):
            cleanup()
            phase = .idle
            status("听写",error.localizedDescription)
        }
    }

    private func insert(_ text: String, into focus: Focus?) -> Bool {
        guard let focus else { return false }
        let oldValue = focus.editorValue
        guard focus.insert(text) else { return false }
        learning?.stop()
        learning = EditLearning(focus,original:text,oldValue:oldValue,memory:terms)
        return true
    }

    @objc func cancel() {
        session?.cancel()
        cleanup()
        finished()
    }

    func finished() {
        phase = .idle
        status("听写","右 Option 开始实时听写")
    }

    func cleanup() {
        session?.cancel()
        mic.stop()
        session = nil
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor); self.inputMonitor = nil }
        if let foregroundObserver { NSWorkspace.shared.notificationCenter.removeObserver(foregroundObserver); self.foregroundObserver = nil }
        if let escape { UnregisterEventHotKey(escape); self.escape = nil }
        watch = nil
        target = nil
        preview.hide()
    }

    func applicationWillTerminate(_ notification: Notification) {
        cleanup()
        learning?.stop()
        shortcut = nil
        worker.sync { decoder.close() }
    }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = DictationApp()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
