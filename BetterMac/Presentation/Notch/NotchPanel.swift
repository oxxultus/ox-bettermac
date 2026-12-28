import AppKit

final class NotchPanel: NSPanel {
    var interactive = false
    var onOpen: (() -> Bool)?
    var onEscape: (() -> Void)?
    private var consumingOpenClick = false
    init(frame: NSRect = .zero) {
        super.init(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isOpaque = false
        // Liquid Glass can be visible even where WindowServer sees a fully clear
        // backing and sends the click to the window behind us. Keep it hittable.
        backgroundColor = NSColor.black.withAlphaComponent(0.01)
    }

    override var canBecomeKey: Bool { interactive }
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    // A non-key glance can receive a click before SwiftUI has laid out the
    // enlarged transparent button. Handle the entire first click on the panel.
    // Its mouse-up must never hit a control that appeared underneath it.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            consumingOpenClick = !interactive && onOpen?() == true
            if consumingOpenClick { return }
        case .leftMouseDragged where consumingOpenClick: return
        case .leftMouseUp where consumingOpenClick:
            consumingOpenClick = false
            return
        default: break
        }
        super.sendEvent(event)
    }
}
