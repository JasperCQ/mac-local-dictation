import Cocoa
import Carbon.HIToolbox
import IOKit.hidsystem

struct RightOptionTap {
    private var armed = false

    mutating func handle(_ event: NSEvent) -> Bool {
        guard event.type == .flagsChanged, event.keyCode == UInt16(kVK_RightOption) else {
            armed = false
            return false
        }
        let flags = event.modifierFlags
        if flags.contains(.option) {
            armed = flags.intersection([.command,.shift,.control,.function]).isEmpty &&
                flags.rawValue & UInt(NX_DEVICELALTKEYMASK) == 0
            return false
        }
        defer { armed = false }
        return armed && flags.intersection([.command,.shift,.control,.function]).isEmpty
    }
}

final class RightOptionShortcut {
    private var tap = RightOptionTap()
    private var eventTap: CFMachPort?
    private let action: () -> Void
    private var global: Any?
    private var local: Any?

    init(action: @escaping () -> Void) {
        self.action = action
        // Observe before session-level shortcuts can consume the modifier.
        let types: [CGEventType] = [.flagsChanged,.keyDown,.keyUp,.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        if let port = CGEvent.tapCreate(tap:.cghidEventTap, place:.headInsertEventTap, options:.listenOnly,
                eventsOfInterest:mask, callback:{ _,type,event,context in
            if let context {
                let shortcut = Unmanaged<RightOptionShortcut>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    shortcut.tap = RightOptionTap()
                    if let port = shortcut.eventTap { CGEvent.tapEnable(tap:port, enable:true) }
                } else if let key = NSEvent(cgEvent:event), shortcut.tap.handle(key) {
                    DispatchQueue.main.async { shortcut.action() }
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo:Unmanaged.passUnretained(self).toOpaque()) {
            eventTap = port
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil,port,0), .commonModes)
            return
        }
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
        if let eventTap { CFMachPortInvalidate(eventTap) }
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
    }
}
