import AppKit
import SwiftUI

struct SummarySpinningFan: View {
    let rpm: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var angle = 0.0
    @State private var turnDuration = 1.0

    var body: some View {
        let spinning = enabled && !reduceMotion && rpm > 0
        Image(systemName: "fan.fill").resizable().scaledToFit()
            .rotationEffect(.degrees(spinning ? angle : 0))
            .onChange(of: rpm, initial: true) { _, speed in
                turnDuration = min(3, max(0.8, 3000 / Double(max(1, speed))))
            }
            .task(id: spinning) {
                guard spinning else { angle = 0; return }
                // Sample RPM once per turn. SwiftUI interpolates rotation without a per-frame body update.
                while !Task.isCancelled {
                    let duration = turnDuration
                    withAnimation(.linear(duration: duration)) { angle += 360 }
                    do { try await Task.sleep(for: .seconds(duration)) } catch { return }
                }
            }
            .accessibilityHidden(true)
    }
}

struct SummaryDial: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let title: String
    let symbol: String
    let color: Color
    var diameter: CGFloat = 88
    var valueColor: Color? = nil
    var caption: String? = nil
    let commit: (Double) -> Void
    @State private var draft = 0.0
    @State private var editing = false
    @State private var pending: Task<Void, Never>?
    @Environment(\.isEnabled) private var enabled
    @FocusState private var hasKeyboardFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = 0.0

    private var shown: Double { editing ? draft : value }
    private var fraction: Double { min(max((shown - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1) }
    private var visibleFraction: Double { fraction * (editing || reduceMotion ? 1 : reveal) }

    var body: some View {
        let track = Circle().trim(from: 0, to: 0.75)
        ZStack {
            track.stroke(.primary.opacity(0.09), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: visibleFraction * 0.75)
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            if caption == nil {
                Circle().inset(by: 8).trim(from: 0, to: 0.75)
                    .stroke(.secondary.opacity(0.52), style: StrokeStyle(lineWidth: 2.6, dash: [1, (diameter - 16) * .pi / 32 - 1]))
                    .rotationEffect(.degrees(135))
            }
            Circle().fill(.white)
                .frame(width: 12, height: 12)
                .overlay { Circle().strokeBorder(color, lineWidth: 2.5) }
                .offset(x: diameter / 2)
                .rotationEffect(.degrees(135 + visibleFraction * 270))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(Int(shown.rounded()))").font(.system(size: diameter * 0.275, weight: .semibold, design: .rounded))
                Text("%").font(.system(size: diameter * 0.14, weight: .medium, design: .rounded))
                    .foregroundStyle(valueColor ?? .secondary)
            }
            .monospacedDigit()
            .foregroundStyle(valueColor ?? .primary)
            .offset(y: caption == nil ? -1 : -7)
            if let caption {
                Text(caption).font(.caption.weight(.medium)).foregroundStyle(.secondary).offset(y: 17)
            } else {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color).offset(y: diameter * 0.38)
            }
            DialInput(value: shown, range: range, step: step, enabled: enabled) { next, finished, scroll in
                draft = next
                editing = true
                pending?.cancel()
                pending = nil
                if finished && !scroll {
                    commit(next)
                    editing = false
                } else if finished {
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        guard !Task.isCancelled else { return }
                        commit(next)
                        editing = false
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .frame(width: diameter, height: diameter)
        .padding(7)
        .overlay { if hasKeyboardFocus { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
        .opacity(enabled ? 1 : 0.5)
        .focusable(enabled)
        .focused($hasKeyboardFocus)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { adjust(step); return .handled }
        .onKeyPress(.downArrow) { adjust(-step); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(shown.rounded()))%")
        .accessibilityHint("원형으로 드래그하거나 Option 키를 누른 채 스크롤하여 조절합니다.")
        .accessibilityAdjustableAction { direction in adjust(direction == .increment ? step : -step) }
        .help("\(title) · 원형 드래그 · Option + 스크롤 · 위/아래 방향키")
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { reveal = 1 } }
        .onDisappear {
            pending?.cancel()
            if enabled && editing && pending != nil { commit(draft) }
            editing = false
            reveal = 0
        }
        .onChange(of: enabled) { _, active in
            if !active { pending?.cancel(); editing = false }
        }
    }

    private func adjust(_ delta: Double) {
        guard enabled else { return }
        let next = min(max(shown + delta, range.lowerBound), range.upperBound)
        pending?.cancel()
        editing = false
        commit(next)
    }
}

private struct DialInput: NSViewRepresentable {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let enabled: Bool
    let change: (Double, Bool, Bool) -> Void

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) {
        view.value = value; view.range = range; view.step = step
        view.enabled = enabled; view.change = change
    }

    final class InputView: NSView {
        var value = 0.0
        var range = 0.0...100.0
        var step = 1.0
        var enabled = true
        private var previousAngle: Double?
        private var dragSweep = 0.0
        var change: (Double, Bool, Bool) -> Void = { _, _, _ in }
        private var scrollRemainder = 0.0
        override var isFlipped: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard enabled else { return }
            previousAngle = nil
            drag(event, finished: false)
        }
        override func mouseDragged(with event: NSEvent) {
            drag(event, finished: false)
        }
        override func mouseUp(with event: NSEvent) {
            drag(event, finished: true)
            previousAngle = nil
        }
        private func drag(_ event: NSEvent, finished: Bool) {
            guard enabled else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - bounds.midX, point.y - bounds.midY) > 20 else {
                if finished && previousAngle != nil { change(value, true, false) }
                return
            }
            let angle = atan2(point.y - bounds.midY, point.x - bounds.midX) * 180 / .pi
            if let previousAngle {
                // Unwrap the pointer angle; crossing the bottom gap must not jump max → min.
                var delta = angle - previousAngle
                if delta > 180 { delta -= 360 }
                if delta < -180 { delta += 360 }
                dragSweep = min(270, max(0, dragSweep + delta))
            } else {
                let sweep = (angle - 135 + 360).truncatingRemainder(dividingBy: 360)
                dragSweep = sweep <= 270 ? sweep : (sweep < 315 ? 270 : 0)
            }
            previousAngle = angle
            let ratio = dragSweep / 270
            set(range.lowerBound + ratio * (range.upperBound - range.lowerBound), finished: finished)
        }
        override func scrollWheel(with event: NSEvent) {
            if !enabled || (enclosingScrollView != nil && !event.modifierFlags.contains(.option)) {
                super.scrollWheel(with: event)
                return
            }
            guard event.momentumPhase.isEmpty else { return }
            if event.phase == .began { scrollRemainder = 0 }
            scrollRemainder += Double(event.scrollingDeltaY)
            let threshold = event.hasPreciseScrollingDeltas ? 8.0 : 1.0
            let ticks = (scrollRemainder / threshold).rounded(.towardZero)
            guard ticks != 0 else { return }
            scrollRemainder -= ticks * threshold
            set(value + ticks * step, finished: true, scroll: true)
        }
        private func set(_ next: Double, finished: Bool, scroll: Bool = false) {
            value = min(max((next / step).rounded() * step, range.lowerBound), range.upperBound)
            change(value, finished, scroll)
        }
    }
}

private struct NotchDial: View {
    let title: String
    let caption: String
    let symbol: String
    let color: Color
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let compact: Bool
    let commit: (Double) -> Void

    var body: some View {
        HStack(spacing: compact ? 7 : 25) {
            stepButton(-5)
            SummaryDial(value: value, range: range, step: step, title: title, symbol: symbol,
                        color: color, diameter: compact ? 80 : 94,
                        caption: caption, commit: commit)
            stepButton(5)
        }
        .frame(maxWidth: compact ? nil : .infinity)
    }

    private func stepButton(_ delta: Double) -> some View {
        Button { commit(min(range.upperBound, max(range.lowerBound, value + delta))) } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: compact ? 30 : 38, height: compact ? 30 : 38)
                .overlay { Circle().strokeBorder(.primary.opacity(0.16)) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(delta < 0 ? value <= range.lowerBound : value >= range.upperBound)
        .accessibilityLabel("\(title) 5% \(delta < 0 ? "낮추기" : "높이기")")
    }
}

struct SummaryBrightnessCard: View {
    @EnvironmentObject private var controller: NotchController
    @ObservedObject var model: AppModel
    let compact: Bool

    var body: some View {
        let offline = model.displayID == 0
        let name = model.displays.first(where: { $0.displayID == model.displayID })?.name ?? model.displayName
        HStack(spacing: compact ? 8 : 20) {
            VStack(alignment: .leading, spacing: 7) {
                Text("디스플레이").foregroundStyle(.secondary)
                let display = Text(offline ? "디스플레이 없음" : name)
                    .font(.system(size: compact ? 17 : 23, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                if model.displays.count > 1 {
                    Button { controller.pressDisclosure() } label: { display }
                        .buttonStyle(.plain).accessibilityLabel("디스플레이 선택").accessibilityValue(name)
                        .help(name)
                } else { display.help(name) }
                if !offline {
                    let rate = model.refreshRate > 0 ? " · " + model.refreshRate.formatted() + " Hz" : ""
                    Text(model.resolution + rate).font(.callout).monospacedDigit()
                        .foregroundStyle(Color.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider().frame(height: 84)
            NotchDial(title: "밝기", caption: "밝기", symbol: "sun.max.fill", color: .orange, value: model.brightness,
                      range: 0...100, step: 1, compact: compact) {
                model.setDisplayBrightness(displayID: model.displayID, percent: $0)
            }
            .id(model.displayID).disabled(offline)
        }
    }
}

struct SummaryBatteryCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    @Environment(\.colorScheme) private var scheme
    private var hasReading: Bool { model.batteryState != "알 수 없음" && model.batteryState != "확인 중" }
    private var available: Bool { model.batteryProtection && model.chargeEnforcementAvailable }

    var body: some View {
        HStack(spacing: compact ? 8 : 20) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("현재 잔량")
                    Spacer(minLength: 2)
                    if let temperature = model.batteryTemperature {
                        Text(String(format: "%.1f°C", temperature)).monospacedDigit()
                    }
                }.font(.callout).foregroundStyle(.secondary)
                Text(hasReading ? "\(model.batteryLevel)%" : "—")
                    .font(.system(size: 29, weight: .semibold, design: .rounded))
                    .monospacedDigit().accessibilityLabel(hasReading ? "현재 잔량 \(model.batteryLevel)%" : "잔량 확인 중")
                Text(model.batteryPowerStatus).font(.callout.weight(.medium))
                    .foregroundStyle(scheme.notchTint(model.batteryPowerState.color))
                    .help(model.batteryPowerHelp)
                if available {
                    Text(observation).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .help(model.batteryLimitObservation.message ?? observation)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider().frame(height: 84)
            if available {
                NotchDial(title: "충전 상한", caption: "상한", symbol: "bolt.fill", color: model.batteryPowerState.color,
                          value: model.chargeLimit, range: (model.allowChargeLimitsBelow80 ? 30.0 : 80.0)...100,
                          step: 5, compact: compact) { model.chargeLimit = $0 }
                    .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress ||
                              model.batteryPolicyNeedsUpdate || model.calibrationMode)
            } else {
                VStack(spacing: 10) {
                    Text(model.batteryProtection ? "충전 제어 권한이 필요합니다" : "충전 보호가 꺼져 있습니다")
                        .font(.callout).multilineTextAlignment(.center)
                    Button("볼트에서 설정 열기") { model.openFeature(.battery) }.buttonStyle(PanelActionStyle())
                }.frame(maxWidth: .infinity)
            }
        }
    }

    private var observation: String {
        if model.batteryPolicyNeedsUpdate { return "충전 제어 업데이트 필요" }
        if model.batteryPowerState == .automatic { return "어댑터 연결 · 상한 \(model.displayedChargeLimit)%" }
        switch model.batteryLimitObservation.state {
        case .systemGauging: return model.autoDischarge ? "macOS 잔량 보정 중 · 자동 방전 대기" : "macOS 잔량 보정 중 · 임시 목표 100%"
        case .aboveLimit: return "상한 초과 · 현재 충전 중지"
        case .observed: return "상한 부근에서 충전 중지 관측됨"
        case .waiting: return "충전 중지 확인 중"
        case .delayed: return "충전 중지 확인 지연 · 설정 유지 중"
        case .belowLimit: return "설정 상한에 도달하면 충전 상태를 확인합니다"
        case .idle, .unavailable: return "설정 상한 \(Int(model.chargeLimit))%"
        }
    }
}
