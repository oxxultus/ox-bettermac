import SwiftUI

struct SummaryTimerCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    var openSettings: (() -> Void)? = nil

    static func clock(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(ceil(interval)))
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    var body: some View {
        let forever = model.preventSleep && model.preventSleepUntil == nil
        let layout = compact ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            if let openSettings {
                Button(action: openSettings) { clockFace(forever: forever) }
                    .buttonStyle(.plain).help("타이머 설정")
            } else {
                clockFace(forever: forever)
            }
            HStack(spacing: 8) {
                if openSettings != nil && !model.preventSleep {
                    Button("30분") { model.startPreventSleep(minutes: 30) }
                    Button("1시간") { model.startPreventSleep(minutes: 60) }
                }
                PanelOption(title: "항상 켜기", active: forever, expand: false) {
                    if !forever { model.startPreventSleep(minutes: nil) }
                }
                if model.preventSleep {
                    Button { model.stopPreventSleep() } label: { Label("끄기", systemImage: "power") }
                        .buttonStyle(PanelActionStyle(kind: .stop))
                        .accessibilityLabel("잠자기 방지 끄기")
                }
            }
            .buttonStyle(PanelActionStyle()).fixedSize()
        }
    }

    private func clockFace(forever: Bool) -> some View {
        Group {
            if let end = model.preventSleepUntil, model.preventSleep {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, end.timeIntervalSince(context.date))
                    VStack(alignment: .leading, spacing: 5) {
                        if !compact { Text("남은 시간").font(.callout).foregroundStyle(.secondary) }
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(Self.clock(remaining))
                                .font(.system(size: compact ? 28 : 38, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .accessibilityLabel("남은 시간 " + Self.clock(remaining))
                            Text(end.formatted(date: .omitted, time: .shortened) + " 종료")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        if let start = model.preventSleepStartedAt {
                            ProgressView(value: min(1, remaining / max(1, end.timeIntervalSince(start))))
                                .tint(.indigo).controlSize(.small).accessibilityHidden(true)
                        }
                    }
                }
            } else {
                HStack(spacing: 14) {
                    if forever {
                        Image(systemName: "infinity").font(.system(size: compact ? 27 : 48)).foregroundStyle(.indigo)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(forever ? "항상 켜기" : "00:00:00").font(.title2.weight(.semibold)).monospacedDigit()
                        if !compact {
                            Text(forever ? "직접 끌 때까지 유지합니다." : "잠자기 방지가 꺼져 있습니다.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: compact ? .center : .leading).contentShape(Rectangle())
    }
}

struct SummaryNetworkCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool

    @State private var historyCount = 10

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
        VStack(spacing: 14) {
            layout {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Text("실시간 전송량").font(.headline)
                        Spacer()
                        Text("Mbps").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        metric("다운로드", value: model.liveDownloadMbps, symbol: "arrow.down.left", color: .blue, key: \.received)
                        metric("업로드", value: model.liveUploadMbps, symbol: "arrow.up.right", color: .teal, key: \.sent)
                    }
                }
                .frame(maxWidth: compact ? .infinity : 265)
                if !compact { Divider().frame(height: 118) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("측정 기록").font(.headline)
                        Spacer()
                        Picker("표시할 기록", selection: $historyCount) {
                            ForEach([5, 10, 30], id: \.self) { Text("\($0)건").tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    if model.speedTestHistory.isEmpty {
                        Text("속도를 측정하면 여기에 기록이 표시됩니다.").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 55)
                    } else {
                        SpeedHistoryChart(samples: Array(model.speedTestHistory.suffix(historyCount)))
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                let failed = model.speedTestPhase == "오류"
                VStack(alignment: .leading, spacing: 4) {
                    if model.isTestingSpeed {
                        Text("\(model.speedTestPhase) 측정 중 · \(Int(model.speedTestProgress * 100))%")
                        ProgressView(value: model.speedTestProgress).controlSize(.small)
                            .accessibilityLabel("속도 측정 진행률")
                    } else if failed || model.speedTestPhase == "취소" {
                        Text(model.speedTestResult ?? model.speedTestPhase).fixedSize(horizontal: false, vertical: true)
                    } else if let last = model.speedTestHistory.last {
                        Text(String(format: "최근 측정   ↓ %.1f   ↑ %.1f Mbps", last.downloadMbps, last.uploadMbps))
                            .help(last.date.formatted())
                    }
                    Text("Cloudflare · 회당 약 45 MB").font(.caption).foregroundStyle(.secondary)
                }.font(.callout).monospacedDigit()
                Spacer(minLength: 0)
                Button {
                    if model.isTestingSpeed { model.cancelSpeedTest() } else { model.runSpeedTest() }
                } label: {
                    Label(model.isTestingSpeed ? "취소" : failed ? "다시 시도" : "속도 측정",
                          systemImage: model.isTestingSpeed ? "xmark" : "speedometer")
                }
                .buttonStyle(PanelActionStyle(kind: model.isTestingSpeed ? .normal : .primary)).fixedSize()
                .disabled(!model.isTestingSpeed && !model.hasNetworkLink)
                .help(model.isTestingSpeed ? "측정 취소" : "Cloudflare에 접속 IP가 전달되며 약 45 MB를 사용합니다.")
            }
        }
        .padding(15)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13))
    }

    private func metric(_ title: String, value: Double?, symbol: String, color: Color,
                        key: KeyPath<TrafficSample, Double>) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold))
            Text(value.map { String(format: $0 >= 100 ? "%.0f" : "%.2f", $0) } ?? "—")
                .font(.system(size: compact ? 20 : 24, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1)
            TrafficTrace(samples: model.trafficHistory, key: key, color: color)
                .frame(height: compact ? 14 : 24).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct TrafficTrace: View {
    let samples: [TrafficSample]
    let key: KeyPath<TrafficSample, Double>
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let first = samples.first, let last = samples.last, last.time > first.time else { return }
            let peak = max(0.1, samples.map { $0[keyPath: key] }.max() ?? 0)
            let duration = last.time.timeIntervalSince(first.time)
            var path = Path()
            for sample in samples {
                let point = CGPoint(x: size.width * sample.time.timeIntervalSince(first.time) / duration,
                                    y: 1 + (size.height - 3) * (1 - sample[keyPath: key] / peak))
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
            path.closeSubpath()
            context.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(0.22), color.opacity(0.025)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
    }
}
