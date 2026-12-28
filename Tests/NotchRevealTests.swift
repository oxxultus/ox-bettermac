import SwiftUI

private final class PanelSize: ObservableObject {
    @Published var height: CGFloat = 216
    @Published var closing = false
}

private struct TestPanel: View {
    @ObservedObject var size: PanelSize

    var body: some View {
        Color.white.frame(height: size.height).mask(alignment: .top) {
            NotchReveal(visibleHeight: size.closing ? 5 : size.height, radius: size.closing ? 8 : 26,
                        visibleWidth: size.closing ? 140 : 200)
                .animation(.linear(duration: 3), value: size.height)
        }
    }
}

@main
struct NotchRevealTests {
    @MainActor static func main() async throws {
        precondition(NotchMotion.delay(for: 0) == 0 && NotchMotion.delay(for: 1) == 0.03)
        precondition(NotchMotion.delay(for: 99) == 0.15)
        precondition(NotchMotion.resistance(0) == 0)
        precondition(NotchMotion.resistance(-30) == -NotchMotion.resistance(30))
        precondition(NotchMotion.resistance(30) < NotchMotion.resistance(3000) && NotchMotion.resistance(3000) < 9)
        precondition(NotchMotion.shouldClose(CGSize(width: 2, height: -33)))
        precondition(!NotchMotion.shouldClose(CGSize(width: 0, height: -32)))
        precondition(!NotchMotion.shouldClose(CGSize(width: 90, height: -40)))
        precondition(!NotchMotion.shouldClose(CGSize(width: 0, height: 90)))
        let rest = CGSize(width: 140, height: 5)
        let glance = CGSize(width: 300, height: 78)
        let tools = CGSize(width: 888, height: 560)
        func sizeAt(_ x: CGFloat) -> CGSize {
            NotchReveal.opening(x, rest: rest, glance: glance, tools: tools)
        }
        precondition(sizeAt(0) == rest && sizeAt(NotchReveal.glanceStop) == glance && sizeAt(1) == tools)
        precondition(sizeAt(0.5) == CGSize(width: tools.width, height: glance.height))
        for step in 1...100 {
            let before = sizeAt(CGFloat(step - 1) / 100)
            let after = sizeAt(CGFloat(step) / 100)
            precondition(before.width <= after.width && before.height <= after.height)
            precondition(step > 50 || step < 20 || after.height == glance.height)
            precondition(step < 50 || after.width == tools.width)
        }

        let dwell = NotchDwell()
        var triggers = 0
        dwell.begin { triggers += 1 }
        try await Task.sleep(for: .milliseconds(80))
        dwell.cancel()
        dwell.begin { triggers += 1 }
        dwell.begin(after: .milliseconds(1)) { triggers += 100 }
        try await Task.sleep(for: .milliseconds(1800))
        precondition(triggers == 0, "Hover opened too soon")
        try await Task.sleep(for: .milliseconds(400))
        precondition(triggers == 1, "An interrupted dwell survived or expansion was lost")
        _ = NSApplication.shared
        let size = PanelSize()
        let host = NSHostingView(rootView: TestPanel(size: size))
        host.sizingOptions = []
        let panel = NotchPanel(frame: NSRect(x: 0, y: 198, width: 200, height: size.height))
        precondition(!panel.isOpaque && (0.005...0.02).contains(panel.backgroundColor.alphaComponent),
                     "Clear glass must retain a hit surface")
        var opens = 0
        panel.onOpen = {
            opens += 1
            panel.interactive = true
            return true
        }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 100, y: 36), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: panel.windowNumber, context: nil, eventNumber: 1,
                                           clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            panel.sendEvent(event)
        }
        precondition(opens == 1 && panel.canBecomeKey, "One click must open the panel once")
        panel.onOpen = nil
        panel.contentView = host

        // A constant-size host misses the one-frame recentering when the actual panel grows.
        func snapshot() -> NSBitmapImageRep {
            host.layoutSubtreeIfNeeded()
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap
        }
        try await Task.sleep(for: .milliseconds(80))
        let initial = snapshot()
        size.height = 414
        panel.setFrame(NSRect(x: 0, y: 0, width: 200, height: size.height), display: false)
        try await Task.sleep(for: .milliseconds(60))
        let frame = snapshot()
        precondition(frame.pixelsHigh > initial.pixelsHigh)
        let x = frame.pixelsWide / 2
        precondition(frame.colorAt(x: x, y: 0)!.alphaComponent > 0.99, "Notch header disappeared")
        precondition(frame.colorAt(x: x, y: frame.pixelsHigh - 1)!.alphaComponent < 0.01, "Reveal skipped")
        // Interrupt the opening. The panel must contract on both axes without drifting off center.
        withAnimation(.linear(duration: 0.8)) { size.closing = true }
        try await Task.sleep(for: .milliseconds(280))
        let partial = snapshot()
        let width = partial.pixelsWide
        let row = (0..<width).filter { partial.colorAt(x: $0, y: 1)!.alphaComponent > 0.5 }
        precondition(row.count > width * 7 / 10 && row.count < width, "Width snapped on exit")
        precondition(abs(row.first! + row.last! + 1 - width) <= 1, "Notch center moved")
        precondition(partial.colorAt(x: x, y: initial.pixelsHigh - 1)!.alphaComponent < 0.01,
                     "Height failed to retract")
        withAnimation(NotchMotion.fold(full: true, glance: false)) { size.closing = false }
        try await Task.sleep(for: .milliseconds(440))
        let reopened = snapshot()
        precondition(reopened.colorAt(x: 5, y: 1)!.alphaComponent > 0.99)
        precondition(reopened.colorAt(x: x, y: reopened.pixelsHigh - 2)!.alphaComponent > 0.99)
        print("Notch stays top-centered during opening, closing and reentry")
    }
}
