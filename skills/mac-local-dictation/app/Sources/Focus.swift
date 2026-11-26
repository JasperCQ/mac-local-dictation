import Cocoa
import ApplicationServices
import Carbon.HIToolbox

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

private func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

private func geometry(_ element: AXUIElement) -> CGRect? {
    guard let p = attribute(element,kAXPositionAttribute), let s = attribute(element,kAXSizeAttribute),
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(p as! AXValue,.cgPoint,&point), AXValueGetValue(s as! AXValue,.cgSize,&size) else { return nil }
    return CGRect(origin: point, size: size)
}

struct Focus {
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement?
    let anchor: CGPoint

    static func current() -> Focus? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(), let host = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(host.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let window = elementAttribute(app, kAXFocusedWindowAttribute),
              let frame = geometry(window) else { return nil }
        let field = elementAttribute(app, kAXFocusedUIElementAttribute)
        let opaqueHost = ["com.openai.codex","com.tencent.xinWeChat"].contains(host.bundleIdentifier ?? "")
        var anchor: CGPoint?
        if let field {
            guard attribute(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else { return nil }
            let role = attribute(field,kAXRoleAttribute) as? String ?? ""
            var writable = DarwinBoolean(false)
            AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable)
            if writable.boolValue || [kAXTextFieldRole,kAXTextAreaRole,kAXComboBoxRole].contains(role) {
                var bounds: CFTypeRef?
                if let range = attribute(field,kAXSelectedTextRangeAttribute),
                   AXUIElementCopyParameterizedAttributeValue(field,kAXBoundsForRangeParameterizedAttribute as CFString,range,&bounds) == .success,
                   let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() {
                    var caret = CGRect.zero
                    if AXValueGetValue(bounds as! AXValue,.cgRect,&caret), caret.height > 0 { anchor = caret.origin }
                }
                anchor = anchor ?? geometry(field)?.origin
            } else if !opaqueHost || ![kAXGroupRole,"AXWebArea",kAXWindowRole].contains(role) { return nil }
        } else if !opaqueHost { return nil }
        // These two hosts may expose only the window. Place the preview near the
        // pointer in the composer, or at the bottom of the active window.
        let mouse = CGEvent(source:nil)?.location
        let fallback = CGPoint(x:frame.midX, y:frame.maxY - 70)
        let nearInput = mouse.flatMap { frame.contains($0) && $0.y > frame.maxY - min(180,frame.height/3) ? $0 : nil }
        return Focus(pid:host.processIdentifier, window:window, field:field, anchor:anchor ?? nearInput ?? fallback)
    }

    func stillFocused() -> Bool {
        guard let now = Focus.current(), pid == now.pid, CFEqual(window,now.window) else { return false }
        switch (field,now.field) {
        case (nil,nil): return true
        case let (a?,b?): return CFEqual(a,b)
        default: return false
        }
    }

    var editorValue: String? {
        guard let field, let role = attribute(field,kAXRoleAttribute) as? String,
              [kAXTextAreaRole,kAXTextFieldRole,kAXComboBoxRole].contains(role) else { return nil }
        return attribute(field,kAXValueAttribute) as? String
    }

    var selectedWord: String? {
        guard let field else { return nil }
        return attribute(field,kAXSelectedTextAttribute) as? String
    }

    func insert(_ text: String) -> Bool {
        guard stillFocused() else { return false }
        // A normal paste also works in web editors that ignore AXSelectedText writes.
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
              stillFocused() else { return false }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}

// Window notifications also catch a switch away and back between timer ticks.
final class WindowWatch {
    private var observer: AXObserver?
    private let app: AXUIElement
    let changed: () -> Void

    init(pid: pid_t, changed: @escaping () -> Void) {
        self.changed = changed
        app = AXUIElementCreateApplication(pid)
        let result = AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            Unmanaged<WindowWatch>.fromOpaque(context).takeUnretainedValue().changed()
        }, &observer)
        guard result == .success, let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, context)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    deinit {
        guard let observer else { return }
        AXObserverRemoveNotification(observer, app, kAXFocusedWindowChangedNotification as CFString)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
