import SwiftUI
import WidgetKit

struct ControlEntry: TimelineEntry {
    let date: Date
    let state: WidgetState?

    static var example: Self {
        let now = Date.now
        let hardware = WidgetState.read()
        return .init(date: now, state: .init(timer: .running(until: now.addingTimeInterval(1800)),
            battery: .init(level: 65, status: .adapter, limit: 65, temperature: 32),
            batteryNote: "", fans: .init(speeds: [1850, 1920], status: "자동 제어"), updated: now,
            hasBattery: hardware?.hasBattery, hasFans: hardware?.hasFans))
    }
}

struct ControlsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ControlEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (ControlEntry) -> Void) {
        completion(context.isPreview ? .example : .init(date: .now, state: WidgetState.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ControlEntry>) -> Void) {
        let now = Date.now
        let state = WidgetState.read()
        let refresh = now.addingTimeInterval(900)
        var entries = [ControlEntry(date: now, state: state)]
        if case .running(let end?) = state?.timer, end > now, end < refresh {
            entries.append(ControlEntry(date: end, state: state))
        }
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

private func configuration(_ kind: WidgetState.Kind, _ name: String, _ detail: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind.id, provider: ControlsProvider()) { entry in
        WidgetPanel(kind: kind, entry: entry)
            .containerBackground(.background, for: .widget)
            .widgetURL(entry.state?.supports(kind) == false ? WidgetState.Kind.overview.url : kind.url)
    }
    .configurationDisplayName(name)
    .description(detail)
    .supportedFamilies(kind == .overview ? [.systemMedium, .systemLarge] : [.systemSmall])
}

private struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.overview, "한눈에 보기", "이 Mac의 상태를 확인하고 잠자기 타이머를 제어합니다.")
    }
}

private struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.battery, "배터리", "잔량과 전원 상태, 설정한 충전 상한을 확인합니다.")
    }
}

private struct FanWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.turbine, "팬", "가장 빠른 팬의 속도와 제어 상태를 확인합니다.")
    }
}

private struct TimerWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.caffeine, "잠자기 방지", "30분이나 1시간 동안 Mac을 깨워 두거나 타이머를 중지합니다.")
    }
}

// WidgetBundleBuilder only accepts availability conditions. Choose the bundle
// at launch from the last snapshot. Existing timelines are also filtered in WidgetPanel.
@main
enum BetterMacWidgets {
    static func main() {
        let state = WidgetState.read()
        switch (state?.supports(.battery) != false, state?.supports(.turbine) != false) {
        case (true, true): AllWidgets.main()
        case (true, false): BatteryWidgets.main()
        case (false, true): FanWidgets.main()
        case (false, false): TimerWidget.main()
        }
    }
}

private struct BatteryWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        BatteryWidget()
        TimerWidget()
    }
}

private struct FanWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        FanWidget()
        TimerWidget()
    }
}

private struct AllWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        BatteryWidget()
        FanWidget()
        TimerWidget()
    }
}
