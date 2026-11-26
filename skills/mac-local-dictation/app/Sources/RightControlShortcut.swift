import Cocoa
import Carbon.HIToolbox
import IOKit.hidsystem

struct RightControlTap {
    private var armed = false

    mutating func handle(_ event: NSEvent) -> Bool {
        guard event.type == .flagsChanged, event.keyCode == UInt16(kVK_RightControl) else {
            armed = false
            return false
        }
        let flags = event.modifierFlags
        if flags.contains(.control) {
            armed = flags.intersection([.command,.shift,.option,.function]).isEmpty &&
                flags.rawValue & UInt(NX_DEVICELCTLKEYMASK) == 0
            return false
        }
        defer { armed = false }
        return armed && flags.intersection([.command,.shift,.option,.function]).isEmpty
    }
}

final class RightControlShortcut {
    private var tap = RightControlTap()
    private var global: Any?
    private var local: Any?

    init(action: @escaping () -> Void) {
        let events: NSEvent.EventTypeMask = [.flagsChanged,.keyDown,.keyUp,.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel]
        let observe: (NSEvent) -> Void = { [weak self] event in
            if self?.tap.handle(event) == true { action() }
        }
        global = NSEvent.addGlobalMonitorForEvents(matching:events,handler:observe)
        local = NSEvent.addLocalMonitorForEvents(matching:events) { event in
            observe(event)
            return event
        }
    }

    deinit {
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
    }
}
