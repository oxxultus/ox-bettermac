import SwiftUI

/// A read-only face shared by the live panel and the layout editor.
struct NotchTile: View {
    let feature: Feature
    @ObservedObject var conversion: FileConversion
    var vpn: (count: Int, status: String)? = nil
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var look = MacLook.shared

    private var reading: (symbol: String, value: String, tint: Color, lit: Bool) {
        switch feature {
        case .battery:
            let known = model.batteryPowerState != .unknown
            let status = model.batteryPowerState == .adapter ? "어댑터" : model.batteryPowerStatus
            let value = known ? "\(model.batteryLevel)% \(status)" : "확인 중"
            return ("battery.75percent", value, model.batteryPowerState.color, known)
        case .turbine:
            let rpm = model.fanHelperResponsive ? model.fans.map(\.currentRPM).max() : nil
            return ("fan", rpm.map { "\($0.formatted()) RPM" } ?? "확인 중", .teal, (rpm ?? 0) > 0)
        case .network:
            let online = (vpn?.count ?? 0) > 0
            return (online ? "checkmark.shield.fill" : "shield", vpn?.status ?? "확인 중",
                    Color(rgb: scheme == .dark ? 0x5EE4B4 : 0x06BF88), online)
        case .caffeine:
            return ("cup.and.saucer", model.preventSleep ? (model.preventSleepUntil == nil ? "항상 켜기" : model.preventSleepStatus) : "꺼짐", .indigo, model.preventSleep)
        case .display:
            let online = model.displayID != 0
            return ("sun.max", online ? "\(Int(model.brightness.rounded()))%" : "연결 대기", .orange, online && model.brightness > 0)
        case .conversion:
            let value = switch conversion.stage {
            case .empty: "파일 선택"
            case .ready: conversion.files.count == 1 ? (conversion.files.first?.lastPathComponent ?? "준비됨") : "\(conversion.files.count)개 준비됨"
            case .running: "변환 중"
            case .finished: "결과 보기"
            }
            return ("doc.badge.arrow.up", value, look.tint, conversion.stage == .running)
        case .translation:
            return (feature.symbol, model.translation.status, look.tint, model.translation.request != nil)
        default: return (feature.symbol, "", look.tint, false)
        }
    }

    var body: some View {
        let info = reading
        let action = feature == .conversion || feature == .translation
        let active = action ? scheme.controlTint(rgb: look.accent) : scheme.notchTint(info.tint)
        let color = info.lit ? active : Color.secondary
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                color
                    .frame(width: 31, height: 31)
                    .mask { Image(systemName: info.symbol).font(.system(size: 16, weight: .medium)) }
                    .background(info.lit ? info.tint.opacity(0.13) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10))
                Spacer(minLength: 0)
                Circle().fill(info.lit ? color : .clear)
                    .overlay { Circle().strokeBorder(color.opacity(0.75), lineWidth: 1) }
                    .frame(width: 7, height: 7)
                    .padding(.top, 2)
            }
            Spacer(minLength: 5)
            Text(feature.quickTitle)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            Group {
                if feature == .caffeine, model.preventSleep, let end = model.preventSleepUntil {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(SummaryTimerCard.clock(end.timeIntervalSince(context.date)))
                    }
                } else {
                    Text(info.value)
                }
            }
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1).truncationMode(.middle)
                .padding(.top, 5).help(info.value)
        }
        .padding(12)
        .frame(maxWidth: .infinity).frame(height: NotchLayout.tile)
        .background(scheme.panelCard, in: shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.11)) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.quickTitle), \(info.value)")
        .accessibilityValue(info.lit ? "표시등 켜짐" : "표시등 꺼짐")
    }
}
