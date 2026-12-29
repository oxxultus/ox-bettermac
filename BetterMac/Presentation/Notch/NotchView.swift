import SwiftUI
import VPNKit

struct NotchView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject var model: AppModel
    @ObservedObject var look: MacLook
    @ObservedObject var conversion: FileConversion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    @Namespace private var selection
    @State private var revealed = NotchController.Mode.resting
    private var scheme: ColorScheme { look.mode.scheme ?? systemScheme }
    private var tint: Color { scheme.controlTint(rgb: look.accent) }

    private var expression: RobotEyes.Expression {
        if controller.mode == .drop { return .drop }
        if controller.selected == .conversion {
            if conversion.stage == .running { return .busy }
            if conversion.stage == .finished && conversion.message == nil { return .happy }
        }
        return .awake
    }

    private var watchVPN: Bool {
        (controller.mode == .glance || controller.mode == .tools) && controller.grid.features.contains(.network)
    }

    var body: some View {
        quickPanel
            .task(id: watchVPN) { if watchVPN { await VPNView.monitorNotch() } }
            .allowsHitTesting(!controller.retracting)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environmentObject(model)
            .environmentObject(controller)
            .environment(\.colorScheme, scheme)
            .accentColor(tint).tint(tint)
            .onChange(of: controller.mode, initial: true) { _, mode in
                revealed = mode
            }
    }

    private var quickPanel: some View {
        let resting = controller.mode == .resting
        let tools = controller.mode == .tools
        return VStack(spacing: NotchLayout.spacing) {
            if resting {
                Color.clear.frame(height: controller.restingSize.height)
            } else {
                header.frame(height: tools ? 42 : 32)
                if tools {
                    tiles
                    if let selected = controller.selected {
                        VStack(spacing: 0) {
                            controls(selected)
                            NotchDisclosure(feature: selected, conversion: conversion)
                        }
                        .modifier(PanelCardSurface())
                        .padding(.top, NotchLayout.panelGap - NotchLayout.spacing)
                        .allowsHitTesting(controller.folding != .controls)
                        .opacity(controller.folding == .controls ? 0 : 1)
                        .id(selected)
                        .transition(.identity)
                    }
                } else if controller.mode == .drop {
                    Label("여기에 파일 놓기 · \(controller.dragLabel)", systemImage: "square.and.arrow.down")
                        .lineLimit(1).truncationMode(.middle).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity).frame(height: 86)
                        .background(look.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).stroke(look.tint, style: StrokeStyle(dash: [5, 5])) }
                }
            }
        }
        .padding(.top, resting ? 0 : controller.topInset + 5)
        .padding(.horizontal, resting ? 0 : 21)
        .padding(.bottom, tools ? NotchLayout.grip : (resting ? 0 : 17))
        .frame(maxWidth: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if tools {
                NotchGrip { controller.close() }
            }
        }
        .overlay(alignment: .bottom) {
            if controller.mode == .glance {
                Capsule().fill(.secondary).frame(width: 26, height: 3).padding(.bottom, 8)
            }
        }
        .background { NotchGlass(enabled: look.glass && !resting, scheme: scheme, radius: resting ? 8 : 26) }
        .overlay {
            scheme.notchSurface.opacity(resting ? 1 : 0)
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
        // Keep the destination size across modes. Interpolating the window size
        // as well as the aperture would make both axes move at the same time.
        let tools = controller.mode == .tools
        let drop = controller.mode == .drop
        let height = tools ? (controller.retracting ? controller.toolsHeight : controller.visibleSize.height)
                           : controller.tileHeight
        let progress: CGFloat = collapsed ? 0 : (controller.mode == .glance ? NotchReveal.glanceStop : 1)
        return NotchReveal(visibleHeight: drop ? controller.dropSize.height : height,
                           radius: collapsed ? 8 : (tools ? 18 : 24),
                           visibleWidth: drop ? controller.dropSize.width : controller.grid.width,
                           border: border, aperture: progress, rest: controller.restingSize,
                           glance: controller.glanceSize)
            .animation(reduceMotion || collapsed ? nil :
                (tools ? NotchMotion.openTools : NotchMotion.hover), value: controller.mode)
            .animation(reduceMotion || collapsed || !tools ? nil : NotchMotion.reveal, value: controller.toolsHeight)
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
                    face.offset(y: -5).frame(width: 100, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("BetterMac 개요 열기").help("BetterMac 개요 열기")
            } else { face }
            if controller.mode == .tools {
                HStack(spacing: 8) {
                    action("slider.horizontal.3", "모양과 노치") { controller.open(.appearance) }
                    Spacer()
                    if watchVPN && controller.selected != .network {
                        VPNStatus { _, conflicts in
                            if conflicts > 0 {
                                Button(action: controller.showVPNList) {
                                    Label("대역 겹침 \(conflicts)건", systemImage: "exclamationmark.triangle")
                                        .padding(.horizontal, 7).padding(.vertical, 5)
                                        .background(.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain).foregroundStyle(scheme.notchTint(.orange))
                                .help("겹치는 VPN과 대역 확인")
                            }
                        }
                    }
                    action(controller.pinned ? "pin.fill" : "pin", controller.pinned ? "고정 해제" : "노치 고정") {
                        controller.pinned.toggle()
                    }
                    action("xmark", "노치 접기") { controller.close() }
                }.font(.system(size: 12, weight: .medium)).lineLimit(1)
            } else if controller.mode == .glance {
                HStack(spacing: 14) {
                    if controller.grid.features.contains(.battery), model.batteryPowerState != .unknown,
                       (model.isProtectionActive && model.chargeEnforcementAvailable) || model.isBatteryCharging {
                        Image(systemName: "battery.75percent")
                            .foregroundStyle(scheme.notchTint(model.batteryPowerState.color))
                            .accessibilityLabel("배터리 \(model.batteryLevel)% \(model.batteryPowerStatus)")
                    }
                    if controller.grid.features.contains(.turbine), model.fanHelperResponsive,
                       let rpm = model.fans.map(\.currentRPM).max(), rpm > 0 {
                        Image(systemName: "fan").foregroundStyle(scheme.notchTint(.teal))
                            .accessibilityLabel("터빈 \(rpm) RPM")
                    }
                    Spacer(minLength: 0)
                    if watchVPN {
                        VPNStatus { count, _ in
                            if count > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark.shield.fill")
                                    Text("\(count)").font(.callout.bold()).monospacedDigit()
                                }
                                .foregroundStyle(scheme.notchTint(.mint))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("VPN \(count)개 연결")
                            }
                        }
                    }
                    if controller.grid.features.contains(.caffeine), model.preventSleep {
                        Image(systemName: "cup.and.saucer.fill").foregroundStyle(scheme.notchTint(.indigo))
                            .accessibilityLabel("잠자기 방지 작동 중")
                    }
                }.font(.system(size: 16, weight: .medium))
            }
        }
    }

    private func action(_ symbol: String, _ label: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).frame(width: 30, height: 30)
                .background(.primary.opacity(0.06), in: Circle()).contentShape(Circle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }

    private var tiles: some View {
        let grid = controller.grid
        return Grid(horizontalSpacing: NotchLayout.spacing, verticalSpacing: NotchLayout.spacing) {
            if grid.features.isEmpty {
                Button("표시할 빠른 제어 선택") { controller.open(.appearance) }
                    .frame(maxWidth: .infinity).frame(height: NotchLayout.tile)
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
        let waiting = revealed != .tools && !reduceMotion
        return Group {
            if feature == .network {
                VPNQuickTile(selected: active, showList: controller.showVPNList,
                             closeList: { controller.pressTile(.network) },
                             openApp: { controller.open(.network) }) { count, status in
                    NotchTile(feature: feature, conversion: conversion, vpn: (count, status))
                }
                .buttonStyle(NotchTileStyle())
            } else {
                Button { controller.pressTile(feature) } label: {
                    NotchTile(feature: feature, conversion: conversion)
                }
                .buttonStyle(NotchTileStyle())
                .accessibilityHint(active ? "조작 패널 접기" : "조작 패널 펼치기")
            }
        }
        .overlay(alignment: .bottom) {
            if active {
                Capsule().fill(.primary).frame(width: 34, height: 3)
                    .matchedGeometryEffect(id: "selected-tool", in: selection)
                    .offset(y: 6)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : NotchMotion.settle, value: active)
        .offset(y: waiting ? -9 : 0)
        .opacity(waiting ? 0 : 1)
        .animation(waiting || reduceMotion ? nil : NotchMotion.reveal.delay(NotchMotion.delay(for: index)), value: waiting)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func controls(_ feature: Feature) -> some View {
        let compact = controller.grid.width < 540
        if feature == .network {
            ScrollView {
                VPNQuickControls { controller.open(.network) }
                    .buttonStyle(PanelActionStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, compact ? 12 : NotchLayout.inset)
                    .padding(.top, 15).padding(.bottom, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controller.fitVPNList($0) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: controller.vpnHeight)
        } else {
            VStack(spacing: 10) {
                NotchHeading(feature: feature)
                Group {
                    switch feature {
                    case .battery: SummaryBatteryCard(model: model, compact: compact)
                    case .turbine: TurbineQuickControl(model: model, compact: compact)
                    case .caffeine: SummaryTimerCard(model: model, compact: compact) { controller.pressDisclosure() }
                    case .display: SummaryBrightnessCard(model: model, compact: compact)
                    case .translation:
                        if #available(macOS 15, *) {
                            TranslationControls(translation: model.translation, surface: .notch)
                        }
                    case .conversion: ConversionControls(conversion: conversion, compact: true, narrow: compact)
                    default: EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, compact ? 12 : NotchLayout.inset)
            .padding(.vertical, 15)
            .frame(height: NotchLayout.surfaceHeight(feature: feature, width: controller.grid.width,
                                                    hasMessage: conversion.message != nil))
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
