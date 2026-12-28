import VPNKit
import SwiftUI
import Charts

struct NetworkView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmClearHistory = false
    @State private var showConnections = false
    @State private var showHistory = false
    @State private var showSpeed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VPNView(windowRequest: model.windowRequest)
            Divider()
            DisclosureGroup(isExpanded: $showSpeed) {
                speedTest.padding(.top, 12)
            } label: {
                HStack(spacing: 10) {
                    Label("네트워크 및 속도 측정", systemImage: "speedometer").font(.headline)
                    Spacer()
                    Text(model.isTestingSpeed ? "\(model.speedTestPhase) 측정 중" :
                        model.ethernetConnected ? "유선 연결됨" : model.wifiConnected ? "Wi-Fi 연결됨" : "연결 안 됨")
                        .foregroundStyle(.secondary).font(.callout)
                    if model.isTestingSpeed && !showSpeed {
                        Button("취소") { model.cancelSpeedTest() }.controlSize(.small)
                    }
                }.padding(.vertical, 6)
            }
        }
        .onAppear {
            model.requestNetworkRefresh()
            if model.isTestingSpeed { showSpeed = true }
        }
    }

    private var speedTest: some View {
        DashboardCard(
            title: "인터넷 속도", symbol: "speedometer", minimumHeight: 0,
            helpText: "현재 Mac의 네트워크 경로로 측정합니다. VPN을 연결해도 분할 터널 설정에 따라 측정 트래픽이 VPN을 거치지 않을 수 있습니다.",
            actionTitle: model.isTestingSpeed ? "취소" : "측정",
            actionSymbol: model.isTestingSpeed ? "xmark" : "play.fill",
            actionDisabled: !model.isTestingSpeed && !model.hasNetworkLink,
            action: { model.isTestingSpeed ? model.cancelSpeedTest() : model.runSpeedTest() }
        ) {
            HStack(spacing: 12) {
                speed("다운로드", model.speedTestMbps, unit: "Mbps")
                speed("업로드", model.speedTestUploadMbps, unit: "Mbps")
                speed("지연 시간", model.speedTestLatencyMs, unit: "ms")
            }
            if model.isTestingSpeed {
                ProgressView(value: model.speedTestProgress).tint(.accentColor)
                    .accessibilityLabel("속도 측정 진행률")
            }
            ViewThatFits(in: .horizontal) {
                HStack { progress.fixedSize(); Spacer(); disclosure.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { progress; disclosure }
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            DisclosureGroup(isExpanded: $showConnections) {
                connectionDetails.padding(.top, 10)
            } label: {
                HStack(spacing: 14) {
                    link("유선", icon: "cable.connector", active: model.ethernetConnected)
                    link("Wi-Fi", icon: "wifi", active: model.wifiConnected, disabled: !model.wifiEnabled)
                    Spacer(minLength: 0)
                    if !model.hasNetworkLink {
                        Button("다시 확인") { model.requestNetworkRefresh() }.controlSize(.small)
                    }
                }
            }
            if !model.speedTestHistory.isEmpty {
                Divider()
                DisclosureGroup(isExpanded: $showHistory) {
                    SpeedHistoryChart(samples: model.speedTestHistory).padding(.top, 12)
                    HStack {
                        Text("이 Mac에 최근 30건까지 저장됩니다.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("기록 삭제", role: .destructive) { confirmClearHistory = true }
                            .controlSize(.small).disabled(model.isTestingSpeed)
                    }
                } label: {
                    Label("측정 기록 · \(model.speedTestHistory.count)건", systemImage: "chart.xyaxis.line")
                }
                .alert("측정 기록을 모두 삭제할까요?", isPresented: $confirmClearHistory) {
                    Button("취소", role: .cancel) {}
                    Button("삭제", role: .destructive) { model.clearSpeedTestHistory(); showHistory = false }
                } message: {
                    Text("이 Mac에 저장된 측정 기록 \(model.speedTestHistory.count)건을 삭제합니다. 되돌릴 수 없습니다.")
                }
            }
        }
    }

    private var progress: some View {
        Text(model.isTestingSpeed ? "\(model.speedTestPhase) 측정 중…" :
             model.hasNetworkLink ? (model.speedTestResult ?? "현재 연결로 측정") : "네트워크 연결 없음")
    }

    private var disclosure: some View {
        Text("Cloudflare에 접속 IP 전달 · 측정당 약 45 MB")
    }

    private func speed(_ title: String, _ value: Double?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            let amount = value.map { String(format: unit == "ms" ? "%.0f" : "%.1f", $0) } ?? "—"
            Text("\(amount) \(unit)").font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func link(_ title: String, icon: String, active: Bool, disabled: Bool = false) -> some View {
        Label("\(title) \(active ? "연결됨" : disabled ? "꺼짐" : "연결 안 됨")", systemImage: icon)
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .font(.callout)
    }

    private var connectionDetails: some View {
        VStack(spacing: 10) {
            LabeledContent("기본 경로 IP 주소", value: model.hasNetworkLink ? model.ipAddress : "—")
            LabeledContent("유선 어댑터", value: model.ethernetName)
            LabeledContent("협상 속도", value: model.ethernetConnected ? model.ethernetSpeed : "—")
            Divider()
            Toggle("Wi-Fi", isOn: Binding(get: { model.wifiEnabled }, set: model.setWiFiEnabled))
                .toggleStyle(.switch).controlSize(.small)
            LabeledContent("Wi-Fi 네트워크", value: model.wifiConnected ? model.networkName : "연결 안 됨")
            LabeledContent("링크 속도", value: model.wifiConnected ? String(format: "%.0f Mbps", model.wifiRate) : "—")
            LabeledContent("신호 세기", value: model.wifiConnected ? "\(model.wifiRSSI) dBm" : "—")
        }
    }
}

struct SpeedHistoryChart: View {
    let samples: [SpeedTestSample]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previous = Set<UUID>()
    @State private var progress = 0.0

    var body: some View {
        SpeedLines(samples: samples, previous: previous, progress: reduceMotion ? 1 : progress)
            .task(id: samples.map(\.id)) {
                let ids = Set(samples.map(\.id))
                progress = 0
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) {
                    progress = 1
                } completion: {
                    previous = ids
                }
            }
    }
}

// Animate the input values once so the point symbols and lines share each frame.
private struct SpeedLines: View, Animatable {
    let samples: [SpeedTestSample]
    let previous: Set<UUID>
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let peak = samples.reduce(1.0) { max($0, $1.downloadMbps, $1.uploadMbps) }
        Chart(samples) { sample in
            let scale = previous.contains(sample.id) ? 1 : progress
            LineMark(x: .value("시간", sample.date), y: .value("다운로드", sample.downloadMbps * scale))
                .foregroundStyle(by: .value("항목", "다운로드"))
                .symbol(by: .value("항목", "다운로드"))
            LineMark(x: .value("시간", sample.date), y: .value("업로드", sample.uploadMbps * scale))
                .foregroundStyle(by: .value("항목", "업로드"))
                .symbol(by: .value("항목", "업로드"))
        }
        .chartYScale(domain: 0...(peak * 1.1))
        .chartYAxisLabel("Mbps")
        .frame(height: 125)
        .transaction { $0.animation = nil }
    }
}

struct MetricValue: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
