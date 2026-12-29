import VPNKit
import SwiftUI
import Charts

struct NetworkView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmClearHistory = false
    @State private var showConnections = false
    @State private var showHistory = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VPNView(windowRequest: model.windowRequest)
            VPNHomeAccessory(alwaysVisible: model.isTestingSpeed) { speedTest }
        }
        .onAppear { model.requestNetworkRefresh() }
    }

    private var speedTest: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                Text("네트워크 속도").font(.system(size: 17, weight: .semibold)).fixedSize()
                Label(model.ethernetConnected ? "유선 연결" : model.wifiConnected ? "Wi-Fi 연결" : "연결 안 됨",
                      systemImage: model.ethernetConnected ? "cable.connector" : "wifi")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button {
                    if model.isTestingSpeed { model.cancelSpeedTest() } else { model.runSpeedTest() }
                } label: {
                    Label(model.isTestingSpeed ? "취소" : model.speedTestPhase == "오류" ? "다시 시도" : "속도 측정",
                          systemImage: model.isTestingSpeed ? "xmark" : "speedometer")
                }
                .buttonStyle(PanelActionStyle()).fixedSize()
                .disabled(!model.isTestingSpeed && !model.hasNetworkLink)
                .help("현재 Mac의 네트워크 경로로 측정합니다. 분할 터널 설정에 따라 측정 트래픽이 VPN을 거치지 않을 수 있습니다.")
            }
            let last = model.speedTestHistory.last
            HStack(spacing: 14) {
                speed("다운로드", model.isTestingSpeed ? model.speedTestMbps : last?.downloadMbps, unit: "Mbps")
                Divider().frame(height: 48)
                speed("업로드", model.isTestingSpeed ? model.speedTestUploadMbps : last?.uploadMbps, unit: "Mbps")
                Divider().frame(height: 48)
                speed("지연 시간", model.isTestingSpeed ? model.speedTestLatencyMs : last?.latencyMs, unit: "ms")
            }
            if model.isTestingSpeed {
                ProgressView(value: model.speedTestProgress).tint(scheme.panelAction)
                    .accessibilityLabel("속도 측정 진행률")
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { status.fixedSize(); Spacer(); detailButtons }
                VStack(alignment: .leading, spacing: 10) {
                    status
                    detailButtons.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if showConnections {
                Divider()
                HStack {
                    link("유선", icon: "cable.connector", active: model.ethernetConnected)
                    link("Wi-Fi", icon: "wifi", active: model.wifiConnected, disabled: !model.wifiEnabled)
                    Spacer(minLength: 0)
                    if !model.hasNetworkLink {
                        Button("다시 확인") { model.requestNetworkRefresh() }
                    }
                }
                connectionDetails
            }
            if showHistory && !model.speedTestHistory.isEmpty {
                Divider()
                SpeedHistoryChart(samples: model.speedTestHistory)
                HStack {
                    Text("이 Mac에 최근 30건까지 저장됩니다.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("기록 삭제", role: .destructive) { confirmClearHistory = true }
                        .controlSize(.small).disabled(model.isTestingSpeed)
                }
            }
        }
        .padding(18)
        .modifier(PanelCardSurface())
        .alert("측정 기록을 모두 삭제할까요?", isPresented: $confirmClearHistory) {
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) { model.clearSpeedTestHistory(); showHistory = false }
        } message: {
            Text("이 Mac에 저장된 측정 기록 \(model.speedTestHistory.count)건을 삭제합니다. 되돌릴 수 없습니다.")
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 3) {
            if model.isTestingSpeed {
                Text("\(model.speedTestPhase) 측정 중 · \(Int(model.speedTestProgress * 100))%")
            } else if model.speedTestPhase == "오류" || model.speedTestPhase == "취소" {
                Text(model.speedTestResult ?? model.speedTestPhase)
            }
            if !model.isTestingSpeed, let last = model.speedTestHistory.last {
                Text("최근 측정 · " + last.date.formatted(date: .abbreviated, time: .shortened))
            }
            Text("Cloudflare에 접속 IP 전달 · 측정당 약 45 MB")
        }.font(.callout).foregroundStyle(.secondary)
    }

    private var detailButtons: some View {
        HStack(spacing: 8) {
            Button { showConnections.toggle() } label: {
                Label("연결 정보", systemImage: "network")
            }.buttonStyle(PanelActionStyle(kind: showConnections ? .selected : .normal))
                .accessibilityAddTraits(showConnections ? .isSelected : [])
            Button { showHistory.toggle() } label: {
                Label("측정 기록", systemImage: "chart.bar")
            }.buttonStyle(PanelActionStyle(kind: showHistory ? .selected : .normal))
                .accessibilityAddTraits(showHistory ? .isSelected : [])
                .disabled(model.speedTestHistory.isEmpty)
        }.fixedSize()
    }

    private func speed(_ title: String, _ value: Double?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            let amount = value.map { String(format: unit == "ms" ? "%.0f" : "%.1f", $0) } ?? "—"
            (Text(amount).font(.system(size: 23, weight: .semibold, design: .rounded))
                + Text(" " + unit).font(.callout).foregroundColor(.secondary))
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
