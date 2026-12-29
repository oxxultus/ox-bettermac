import Combine
import SwiftUI

@MainActor
final class NotchController: ObservableObject {
    enum Mode { case resting, glance, tools, drop }
    @Published private(set) var mode = Mode.resting
    let eyes = EyePosition()
    enum Fold { case details, controls, panel }
    @Published private(set) var folding: Fold? {
        didSet { foldGeneration &+= 1 }
    }
    private var foldGeneration = 0
    var retracting: Bool { folding == .panel }
    private(set) var restingSize = CGSize(width: 140, height: 5)
    var glanceSize: CGSize { CGSize(width: 300, height: topInset + 54) }
    var dropSize: CGSize { CGSize(width: 392, height: topInset + 154) }
    var visibleSize: CGSize {
        if retracting { return restingSize }
        switch mode {
        case .resting: return restingSize
        case .glance: return glanceSize
        case .drop: return dropSize
        case .tools: return CGSize(width: grid.width, height: visibleHeight)
        }
    }
    var tileHeight: CGFloat {
        topInset + NotchLayout.header + CGFloat(grid.rows) * NotchLayout.tile
            + CGFloat(grid.rows - 1) * NotchLayout.spacing + NotchLayout.grip
    }
    private var visibleHeight: CGFloat {
        switch folding {
        case .controls: tileHeight
        case .details: toolsHeight - detailHeight
        case .panel, nil: toolsHeight
        }
    }
    @Published private(set) var toolsHeight: CGFloat = 0
    @Published private(set) var topInset: CGFloat = 0
    @Published var pinned = false
    @Published private(set) var dragLabel = ""
    @Published private(set) var selected: Feature? {
        didSet { if oldValue != selected { folding = nil; detailHeight = 0; measuredHeight = 0 } }
    }
    @Published private(set) var vpnHeight: CGFloat = 158
    private var vpnContentHeight: CGFloat = 158
    @Published private(set) var detailHeight: CGFloat = 0
    private var measuredHeight: CGFloat = 0
    var expanded: Bool { detailHeight > 0 }
    @Published private(set) var grid = NotchGrid(features: [], screenWidth: 800)
    private var outsideClick: Any?
    private let panel = NotchPanel()
    private var subscriptions = Set<AnyCancellable>()
    private let glanceDwell = NotchDwell()
    private var dismissal: Task<Void, Never>?
    private let model: AppModel
    private let look: MacLook
    private var beforeDrop = Mode.resting
    private var layersVisible: Bool { look.notch && !model.needsSetup }

    init(model: AppModel, look: MacLook) {
        self.model = model
        self.look = look
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        let host = NotchHost(rootView: NotchView(controller: self, model: model, look: look, conversion: model.conversion))
        host.controller = self
        panel.onOpen = { [weak self] in
            guard let self, self.mode == .glance || self.mode == .resting else { return false }
            self.show(.tools)
            return true
        }
        panel.onEscape = { [weak self] in self?.back() }
        host.sizingOptions = []
        host.registerForDraggedTypes([.fileURL])
        panel.contentView = host
        Publishers.MergeMany([
            look.$notch.map { _ in () }.eraseToAnyPublisher(),
            look.$screen.map { _ in () }.eraseToAnyPublisher(),
            model.$needsSetup.map { _ in () }.eraseToAnyPublisher(),
            look.$eyes.map { _ in () }.eraseToAnyPublisher(),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
                .map { _ in () }.eraseToAnyPublisher(),
            look.$quick.map { _ in () }.eraseToAnyPublisher(),
            model.$unsupportedFeatures.map { _ in () }.eraseToAnyPublisher(),
            model.$disabledFeatures.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher()
        ]).receive(on: RunLoop.main).sink { [weak self] in self?.reposition() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] notification in
                guard let self, !self.pinned, self.panel.interactive,
                      let window = notification.object as? NSWindow, window !== self.panel,
                      window.isVisible, window.styleMask.contains(.titled), !(window is NSPanel),
                      window.parent == nil, window.sheetParent == nil, !self.model.conversion.isPicking else { return }
                self.close()
            }.store(in: &subscriptions)
        model.conversion.$message.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            if self?.selected == .conversion { self?.reposition() }
        }.store(in: &subscriptions)
        model.conversion.$stage.dropFirst().receive(on: RunLoop.main).sink { [weak self] stage in
            guard let self, self.selected == .conversion, stage == .empty || stage == .running else { return }
            self.setExpanded(false)
        }.store(in: &subscriptions)
        model.openQuickControls.sink { [weak self] in self?.show(.tools) }.store(in: &subscriptions)
        model.conversion.$isPicking.dropFirst().receive(on: RunLoop.main).sink { [weak self] picking in
            guard let self, self.selected == .conversion else { return }
            if picking {
                self.eyes.stop()
                self.panel.orderOut(nil)
            } else { self.reposition() }
        }.store(in: &subscriptions)
        model.$windowRequest.dropFirst().sink { [weak self] _ in self?.close() }.store(in: &subscriptions)
        reposition()
    }

    // Keep the panel at its current size until the mask finishes folding.
    func pressTile(_ feature: Feature) {
        guard !retracting else { return }
        if feature != selected || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            toggle(feature)
        } else {
            animateFold(folding == .controls ? nil : .controls)
        }
    }

    func pressDisclosure() {
        guard !retracting else { return }
        if !expanded || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            setExpanded(!expanded)
        } else {
            animateFold(folding == .details ? nil : .details)
        }
    }

    // An interrupted animation also calls its completion. Only the latest fold owns the window.
    private func animateFold(_ next: Fold?) {
        guard folding != next else { return }
        let generation = foldGeneration &+ 1
        let animation = NotchMotion.fold(full: next == .panel || retracting, glance: mode == .glance)
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            folding = next
        } completion: { [weak self] in
            guard let self, self.foldGeneration == generation else { return }
            self.finishFold()
        }
    }

    private func finishFold() {
        switch folding {
        case .controls: if let selected { toggle(selected) }
        case .details: setExpanded(false)
        case .panel: show(.resting)
        case nil: break
        }
    }

    func toggle(_ feature: Feature) {
        guard mode == .tools, model.isFeatureEnabled(feature) else { return }
        dismissal?.cancel()
        selected = selected == feature ? nil : feature
        reposition()
    }

    func showVPNList() {
        guard grid.features.contains(.network), mode == .tools else { return }
        if selected != .network { pressTile(.network) }
        else if folding == .controls { animateFold(nil) }
        if expanded { setExpanded(false) }
    }

    func fitVPNList(_ height: CGFloat) {
        guard selected == .network, folding == nil, height > 0, vpnContentHeight != ceil(height) else { return }
        vpnContentHeight = ceil(height)
        reposition()
    }

    func setExpanded(_ open: Bool) {
        guard mode == .tools, selected != nil, !retracting, expanded != open else { return }
        folding = nil
        measuredHeight = open ? 48 : 0
        reposition()
    }

    func fitDetails(_ height: CGFloat, for feature: Feature) {
        guard expanded, folding == nil, feature == selected, height > 0, measuredHeight != ceil(height) else { return }
        measuredHeight = ceil(height)
        reposition()
    }

    func back() {
        guard !retracting else { return }
        if expanded && folding == nil { pressDisclosure() }
        else if let selected, folding != .controls { pressTile(selected) }
        else { close() }
    }

    private func watchOutsideClicks(_ enabled: Bool) {
        if enabled, outsideClick == nil {
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, !self.pinned, !self.model.conversion.isPicking else { return }
                self.close()
            }
        } else if !enabled, let outsideClick {
            NSEvent.removeMonitor(outsideClick)
            self.outsideClick = nil
        }
    }

    func show(_ next: Mode, focus: Bool = true) {
        glanceDwell.cancel()
        dismissal?.cancel()
        guard layersVisible else { return }
        if folding != nil { folding = nil }
        if next == .resting { selected = nil; pinned = false }
        mode = next
        reposition()
        if next == .tools && focus { panel.makeKey() }
    }

    private func reposition() {
        guard layersVisible, let screen = NSScreen.screens.first(where: { $0.notchIdentifier == look.screen }) ?? NSScreen.screens.first else {
            model.presentedControls = []
            eyes.stop()
            watchOutsideClicks(false)
            panel.orderOut(nil)
            glanceDwell.cancel()
            dismissal?.cancel()
            folding = nil
            selected = nil
            mode = .resting
            pinned = false
            return
        }
        let newGrid = NotchGrid(features: look.quick.visible.filter(model.isFeatureEnabled), screenWidth: screen.frame.width)
        if newGrid != grid { grid = newGrid }
        model.presentedControls = mode == .tools ? Set(grid.features) : []
        if let selected, !model.isFeatureEnabled(selected) || (!grid.features.contains(selected) && selected != .conversion) {
            self.selected = nil
        }
        if mode == .drop && !model.isFeatureEnabled(.conversion) { mode = .resting }
        panel.interactive = mode == .tools
        watchOutsideClicks(panel.interactive)
        let camera = screen.safeAreaInsets.top
        restingSize.width = camera > 0 ? 192 : 140
        let inset = max(24, camera)
        if topInset != inset { topInset = inset }
        let width: CGFloat, height: CGFloat
        switch mode {
        case .resting:
            width = restingSize.width
            height = camera > 0 ? camera + 3 : 7
        case .glance: width = glanceSize.width; height = glanceSize.height
        case .tools:
            width = grid.width
            let extra: CGFloat
            let panelInsets = NotchLayout.panelGap + NotchLayout.disclosure
            switch selected {
            case .network:
                // Keep the list and the secondary controls separately scrollable on short displays.
                let available = screen.frame.maxY - screen.visibleFrame.minY - tileHeight - panelInsets - 12
                let height = min(vpnContentHeight, max(96, min(358, floor(available * 0.59))))
                if height != vpnHeight { vpnHeight = height }
                extra = height
            case .none: extra = 0
            case .some(let feature):
                extra = NotchLayout.surfaceHeight(feature: feature, width: grid.width, hasMessage: model.conversion.message != nil)
            }
            let base = tileHeight + (selected == nil ? 0 : panelInsets + extra)
            let room = max(64, screen.frame.maxY - screen.visibleFrame.minY - base - 12)
            let target = min(measuredHeight, room)
            if target != detailHeight { detailHeight = target }
            height = base + target
            if toolsHeight != height { toolsHeight = height }
        case .drop: width = dropSize.width; height = dropSize.height
        }
        let w = min(width, screen.frame.width)
        let frame = NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - height, width: w, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if look.eyes, mode != .resting, !model.conversion.isPicking, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            eyes.track(origin: CGPoint(x: frame.midX, y: frame.maxY - inset - 21))
        } else {
            eyes.stop()
        }
        if !panel.isVisible, !(selected == .conversion && model.conversion.isPicking) { panel.orderFrontRegardless() }
    }

    func entered() {
        dismissal?.cancel()
        if retracting { animateFold(nil) }
        if mode == .resting { show(.glance) }
        guard mode == .glance else { return }
        glanceDwell.begin { [weak self] in
            guard let self, self.mode == .glance, !self.retracting,
                  self.panel.frame.insetBy(dx: -0.5, dy: -0.5).contains(NSEvent.mouseLocation) else { return }
            // Passive hover must not steal keyboard focus from the user's current app.
            self.show(.tools, focus: false)
        }
    }

    private var canRetract: Bool {
        mode == .glance || (mode == .tools && selected == nil && !pinned)
    }

    func exited() {
        glanceDwell.cancel()
        guard !retracting else { return }
        dismissal?.cancel()
        guard canRetract else { return }
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(85))
            guard !Task.isCancelled, let self, self.canRetract, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
            self.close()
        }
    }

    func close() {
        glanceDwell.cancel()
        guard mode != .resting, !retracting else { return }
        dismissal?.cancel()
        if mode == .drop || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            show(.resting)
        } else {
            animateFold(.panel)
        }
    }

    func open(_ feature: Feature) {
        model.openFeature(feature)
    }

    func beginDrag(_ urls: [URL]) -> NSDragOperation {
        guard model.conversion.enabled, !model.conversion.isPicking, model.conversion.stage != .running,
              !urls.isEmpty, urls.count <= 500 else { return [] }
        if mode != .drop { beforeDrop = mode }
        let label = urls.first?.lastPathComponent ?? ""
        dragLabel = label + (urls.count > 1 ? " 외 \(urls.count - 1)개" : "") + " · " + FileSelection.hint(for: urls)
        show(.drop)
        return .copy
    }

    func dragEnded() {
        guard mode == .drop else { return }
        show(beforeDrop)
        exited()
    }

    func drop(_ urls: [URL]) -> Bool {
        guard mode == .drop, model.conversion.enabled, !urls.isEmpty else { return false }
        model.conversion.add(urls)
        selected = .conversion
        show(.tools)
        return true
    }
}

private final class NotchHost: NSHostingView<NotchView> {
    weak var controller: NotchController?
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // inVisibleRect automatically follows a resize. Replacing it can generate
        // another exit/enter pair while the pointer has never left the notch.
        guard tracking == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { controller?.entered() }
    override func mouseExited(with event: NSEvent) { controller?.exited() }
    private func urls(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { controller?.beginDrag(urls(sender)) ?? [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { controller?.mode == .drop ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.dragEnded() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.mode == .drop }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.drop(urls(sender)) ?? false }
    override func draggingEnded(_ sender: NSDraggingInfo) { controller?.dragEnded() }
}
