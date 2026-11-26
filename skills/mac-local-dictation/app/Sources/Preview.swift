import Cocoa

final class DraftPreview {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let label = NSTextField(wrappingLabelWithString: "")
    init() {
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let view = NSVisualEffectView()
        view.material = .popover
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 8
        view.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 17)
        label.textColor = .secondaryLabelColor
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byCharWrapping
        view.addSubview(label)
        panel.contentView = view
    }

    func show(_ text: String, at position: CGPoint) {
        // AX and CG report y downward from the primary screen's upper edge.
        let anchor = NSPoint(x: position.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - position.y)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let content = text.isEmpty ? "正在听写…" : String(text.suffix(100))
        let font = label.font!
        let limit = min(520, visible.width - 24)
        let width = min(limit, max(112, ceil((content as NSString).size(withAttributes: [.font: font]).width) + 36))
        let bounds = (content as NSString).boundingRect(with: NSSize(width: width - 36, height: 180),
            options: [.usesLineFragmentOrigin,.usesFontLeading], attributes: [.font:font])
        let height = min(84, max(36, ceil(bounds.height) + 16))
        let x = min(max(visible.minX + 4, anchor.x), visible.maxX - width - 4)
        let y = min(max(visible.minY + 4, anchor.y + 3), visible.maxY - height - 4)
        panel.setFrame(NSRect(x:x,y:y,width:width,height:height), display:false)
        label.frame = NSRect(x:12,y:7,width:width-24,height:height-14)
        label.stringValue = content
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
}
