import SwiftUI

struct NotchView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject var model: AppModel
    @ObservedObject var look: MacLook
    @ObservedObject var conversion: FileConversion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    @Namespace private var selection
    @State private var waitingForTools = false
    private var scheme: ColorScheme { look.mode.scheme ?? systemScheme }
    private var tint: Color { scheme.notchTint(look.tint) }

    private var expression: RobotEyes.Expression {
        if controller.mode == .drop { return .drop }
        if controller.selected == .conversion {
            if conversion.stage == .running { return .busy }
            if conversion.stage == .finished && conversion.message == nil { return .happy }
        }
        return .awake
    }

    var body: some View {
        quickPanel
            .modifier(NotchSlide(glancing: controller.mode == .glance))
            .allowsHitTesting(!controller.retracting)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environmentObject(model)
            .environmentObject(controller)
            .environment(\.colorScheme, scheme)
            .accentColor(tint).tint(tint)
            .onChange(of: controller.mode, initial: true) { _, mode in
                waitingForTools = mode != .tools
            }
    }

    private var quickPanel: some View {
        let resting = controller.mode == .resting
        let tools = controller.mode == .tools
        return VStack(spacing: 10) {
            if resting {
                Color.clear.frame(height: controller.restingSize.height)
            } else {
                header.frame(height: tools ? 42 : 32)
                if tools {
                    tiles
                    if let selected = controller.selected {
                        VStack(spacing: 0) {
                            controls(selected)
                                .allowsHitTesting(controller.folding != .controls)
                            NotchDisclosure(feature: selected, conversion: conversion)
                        }
                        .overlay {
                            scheme.notchSurface.opacity(controller.folding == .controls ? 1 : 0)
                                .allowsHitTesting(false)
                        }
                        .id(selected)
                        .transition(.identity)
                    }
                } else if controller.mode == .drop {
                    Label("여기에 파일 놓기 · \(controller.dragLabel)", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity).frame(height: 86)
                        .background(look.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).stroke(look.tint, style: StrokeStyle(dash: [5, 5])) }
                }
            }
        }
        .padding(.top, resting ? 0 : controller.topInset + 5)
        .padding(.horizontal, resting ? 0 : 21)
        .padding(.bottom, tools ? (controller.selected == nil ? 29 : 9) : (resting ? 0 : 17))
        .frame(maxWidth: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if tools && controller.selected == nil {
                NotchGrip { controller.close() }
            }
        }
        .offset(y: controller.retracting && !reduceMotion ? -controller.topInset : 0)
        .background(scheme.notchSurface)
        .overlay {
            scheme.notchSurface.opacity(controller.retracting || resting ? 1 : 0)
                .animation(reduceMotion || resting ? nil : NotchMotion.hover, value: controller.retracting)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Circle().fill(Color(rgb: 0x2D4668)).frame(width: 3, height: 3).padding(.top, 2)
                .opacity(resting || controller.retracting ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay {
            if resting || controller.mode == .glance {
                Button { controller.show(.tools) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("BetterMac 도구 열기")
            }
        }
        .overlay(alignment: .top) {
            if scheme == .light { outline(border: true).allowsHitTesting(false) }
        }
        .mask(alignment: .top) { outline() }
    }

    private func outline(border: Bool = false) -> some View {
        let collapsed = controller.retracting || controller.mode == .resting
        let opening = controller.mode == .tools && waitingForTools && !reduceMotion
        let size = opening && !collapsed ? controller.glanceSize : controller.visibleSize
        return NotchReveal(visibleHeight: size.height, radius: collapsed ? 8 : 26,
                           visibleWidth: size.width, border: border)
            .animation(reduceMotion || collapsed ? nil : NotchMotion.reveal, value: controller.toolsHeight)
            .animation(reduceMotion || collapsed ? nil : NotchMotion.reveal, value: opening)
    }

    @ViewBuilder private var face: some View {
        if look.eyes {
            TrackingEyes(position: controller.eyes, expression: expression, size: controller.mode == .tools ? 14 : 10, tint: tint)
        } else { Text("BetterMac").font(.headline) }
    }

    private var header: some View {
        ZStack {
            if controller.mode == .tools {
                Button { controller.open(.overview) } label: {
                    face.frame(width: 100, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("BetterMac 개요 열기").help("BetterMac 개요 열기")
            } else { face }
            if controller.mode == .tools {
                HStack(spacing: 8) {
                    action("slider.horizontal.3", "모양과 노치") { controller.open(.appearance) }
                    Spacer()
                    action(controller.pinned ? "pin.fill" : "pin", controller.pinned ? "고정 해제" : "노치 고정") {
                        controller.pinned.toggle()
                    }
                    action("xmark", "노치 접기") { controller.close() }
                }
            } else if controller.mode == .glance {
                HStack {
                    if controller.grid.features.contains(.battery), model.batteryPowerState != .unknown {
                        Label("\(model.batteryLevel)%", systemImage: "battery.75percent")
                            .foregroundStyle(scheme.notchTint(model.batteryPowerState.color))
                    }
                    Spacer()
                    if controller.grid.features.contains(.turbine), let rpm = model.fans.map(\.currentRPM).max() {
                        Label(rpm.formatted(), systemImage: "fan")
                    }
                    if controller.grid.features.contains(.caffeine) && model.preventSleep { Image(systemName: "cup.and.saucer.fill") }
                }.font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private func action(_ symbol: String, _ label: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }

    private var tiles: some View {
        let grid = controller.grid
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            if grid.features.isEmpty {
                Button("표시할 빠른 제어 선택") { controller.open(.appearance) }
                    .frame(maxWidth: .infinity).frame(height: 106)
            } else {
                ForEach(0..<grid.rows, id: \.self) { row in
                    GridRow {
                        let range = grid.features.indices.dropFirst(row * grid.columns).prefix(grid.columns)
                        ForEach(range.map { ($0, grid.features[$0]) }, id: \.1) { index, feature in
                            tile(feature, index: index)
                        }
                    }
                }
            }
        }.zIndex(1)
    }

    private func tile(_ feature: Feature, index: Int) -> some View {
        let active = controller.selected == feature && controller.folding != .controls
        let waiting = waitingForTools && !reduceMotion
        return Button { controller.pressTile(feature) } label: {
            NotchTile(feature: feature, conversion: conversion, selected: active)
        }
        .buttonStyle(NotchTileStyle())
        .overlay(alignment: .bottom) {
            if active {
                Capsule().fill(tint).frame(width: 34, height: 3)
                    .matchedGeometryEffect(id: "selected-tool", in: selection)
                    .offset(y: 6)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : NotchMotion.settle, value: active)
        .offset(y: waiting ? -9 : 0)
        .opacity(waiting ? 0 : 1)
        .animation(waiting || reduceMotion ? nil : NotchMotion.reveal.delay(NotchMotion.delay(for: index)), value: waiting)
        .accessibilityHint(active ? "조작 패널 접기" : "조작 패널 펼치기")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func controls(_ feature: Feature) -> some View {
        let compact = controller.grid.width < 460
        switch feature {
        case .battery:
            if model.batteryProtection && model.chargeEnforcementAvailable {
                SummaryBatteryCard(model: model, compact: compact)
            } else {
                Button("볼트에서 충전 제한 설정 열기") { controller.open(feature) }.summarySurface()
            }
        case .turbine: TurbineQuickControl(model: model, compact: compact)
        case .caffeine: SummaryTimerCard(model: model, compact: compact)
        case .display: SummaryBrightnessCard(model: model, compact: compact)
        case .network: SummaryNetworkCard(model: model, compact: compact)
        case .translation:
            if #available(macOS 15, *) {
                TranslationControls(translation: model.translation, surface: .notch)
                    .summarySurface()
            }
        case .conversion:
            ConversionControls(conversion: conversion, compact: true)
                .padding(.horizontal, 18).frame(height: conversion.message == nil ? 176 : 220)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
        default: EmptyView()
        }
    }
}

private struct NotchTileStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: 17).fill(Color.accentColor.opacity(hovering ? 0.08 : 0))
                    .allowsHitTesting(false)
            }
            .offset(y: hovering && !reduceMotion ? -1.5 : 0)
            .animation(reduceMotion ? nil : NotchMotion.hover, value: hovering)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.955 : 1)
            .animation(reduceMotion ? nil : (configuration.isPressed ? .easeOut(duration: 0.07)
                : .spring(duration: 0.32, bounce: 0.36)), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

// Resize the window once. Only its contents move during the hover animation.
private struct NotchSlide: ViewModifier {
    let glancing: Bool
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: glancing && !visible && !reduceMotion ? -54 : 0)
            .animation(reduceMotion || !glancing ? nil : .easeOut(duration: 0.22), value: visible)
            .onChange(of: glancing, initial: true) { _, active in visible = active }
    }
}

private struct TrackingEyes: View {
    @ObservedObject var position: EyePosition
    let expression: RobotEyes.Expression
    let size: CGFloat
    let tint: Color

    var body: some View {
        RobotEyes(expression: expression, size: size, offset: position.offset, tint: tint)
            .animation(.easeOut(duration: 0.085), value: position.offset)
    }
}
