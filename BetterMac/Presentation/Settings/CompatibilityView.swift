import BetterMacDomain
import SwiftUI
import UniformTypeIdentifiers

struct CompatibilityView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var check: CompatibilityCheck

    var body: some View {
        switch check.phase {
        case .checking, .idle:
            HStack {
                ProgressView().controlSize(.small)
                Text("이 Mac의 하드웨어를 확인하고 있습니다.")
            }.padding()
        case .failed:
            DashboardCard(title: "검사 시간 초과", symbol: "clock", minimumHeight: 0,
                          actionTitle: "다시 검사", actionSymbol: "arrow.clockwise", action: check.refresh) {
                Text("기기에서 응답이 없습니다. 잠시 후 다시 검사해 주세요.")
            }
        case .ready(let scan):
            CompatibilityPanel(report: model.compatibilityReport(scan), refresh: check.refresh)
        }
    }
}

private extension HardwareSupport {
    var label: String {
        switch self {
        case .controllable: "제어 가능"
        case .readOnly: "읽기 전용"
        case .unsupported: "미지원"
        case .unverified: "미검증"
        }
    }

    var symbol: String {
        switch self {
        case .controllable: "checkmark.circle.fill"
        case .readOnly: "eye"
        case .unsupported: "minus.circle"
        case .unverified: "questionmark.circle"
        }
    }
}

struct CompatibilityPanel: View {
    let report: CompatibilityReport
    let refresh: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var preview: ExportPreview?
    @State private var status: String?
    private var scan: HardwareScan { report.hardware }

    var body: some View {
        VStack(spacing: 16) {
            DashboardCard(title: scan.chip ?? "이 Mac", symbol: "desktopcomputer", minimumHeight: 0,
                          actionTitle: "다시 검사", actionSymbol: "arrow.clockwise", action: refresh) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(scan.model ?? "모델 미확인")  ·  macOS \(scan.os) \(scan.build ?? "")")
                    Text("펌웨어  \(scan.firmware ?? "미확인")").font(.callout).foregroundStyle(.secondary)
                }
                Divider()
                feature("충전 상한", "battery.75percent", report.charge, chargeDetail)
                Divider()
                feature("자동 방전", "bolt", report.discharge, dischargeDetail)
                Divider()
                feature("팬 속도", "fanblades", report.fanControl, fanDetail)
                Text("제어 가능은 현재 명령을 보낼 수 있다는 뜻입니다. 검사는 충전 상태나 팬 속도를 바꾸지 않습니다.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DashboardCard(title: "호환성 보고서", symbol: "doc.text", minimumHeight: 0) {
                Text("검사 결과는 자동으로 전송되지 않습니다. 공유하려면 내용을 확인한 후 JSON 파일을 저장해 주세요.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack { links }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading) { links }
                }
                if let status { Text(status).font(.callout) }
            }
        }
        .sheet(item: $preview) { item in
            CompatibilityPreview(data: item.data) { status = "보고서를 저장했습니다." }
        }
    }

    @ViewBuilder private var links: some View {
        Button {
            do {
                status = nil
                preview = ExportPreview(data: try report.json())
            } catch { status = "보고서를 만들지 못했습니다. 다시 검사해 주세요." }
        } label: {
            Label("보고서 미리보기", systemImage: "doc.text.magnifyingglass")
        }
        .buttonStyle(PanelActionStyle(kind: .primary))
        Link("GitHub 지원표 ↗", destination: URL(string: "https://github.com/oxxultus/ox-bettermac/blob/main/docs/compatibility.md")!)
            .buttonStyle(PanelActionStyle())
    }

    private func feature(_ title: String, _ icon: String, _ state: HardwareSupport, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: icon).fontWeight(.semibold)
                Spacer()
                Label(state.label, systemImage: state.symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(state == .controllable ? scheme.panelAction : Color.primary)
            }
            Text(detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var chargeDetail: String {
        if scan.batteryPresent == false { return "내장 배터리가 없어 볼트를 숨겼습니다." }
        if scan.batteryPresent == nil { return "내장 배터리를 확인하지 못했습니다." }
        let keys = scan.keys.filter { [.CHTE, .CH0B, .CH0C].contains($0) }.map(\.rawValue)
        let path = report.nativeLimit ? "macOS 충전 상한 지원" : (keys.isEmpty ? "충전 키 미확인" : keys.joined(separator: ", "))
        if !report.chargePathReady { return "볼트와 헬퍼 연결 확인 필요 · \(path)" }
        return path + (report.limitObserved ? " · 상한에서 충전 보류 관측" : " · 충전 보류 미관측")
    }

    private var dischargeDetail: String {
        guard scan.batteryPresent == true else {
            return scan.batteryPresent == false ? "내장 배터리가 필요합니다." : "어댑터 제어 키를 확인하지 못했습니다."
        }
        if scan.adapterLayout == .unexpected { return "CHIE 형식이 예상과 달라 추가 검증이 필요합니다." }
        let keys = scan.keys.filter { [.CHIE, .CH0I, .CH0J].contains($0) }.map(\.rawValue)
        return keys.isEmpty ? "어댑터 제어 키를 읽지 못했습니다." : "어댑터 제어 키  " + keys.joined(separator: ", ")
    }

    private var fanDetail: String {
        if report.fanControl == .unsupported { return "팬이 없는 기종으로 터빈을 숨겼습니다." }
        var details = scan.fans.map { fan -> String in
            guard let low = fan.minimumRPM, let high = fan.maximumRPM else { return "팬 \(fan.index + 1) 범위 미확인" }
            return "팬 \(fan.index + 1)  \(low)–\(high) RPM"
        }
        if details.isEmpty { details.append("팬 제어 범위 미확인") }
        if report.fanControl == .unverified { details.append("모드 또는 센서 응답 미확인") }
        else if !report.fanHelperReady { details.append("터빈과 헬퍼 연결 확인 필요") }
        return details.joined(separator: " · ")
    }
}

private struct ExportPreview: Identifiable {
    let id = UUID()
    let data: Data
}

struct CompatibilityPreview: View {
    let data: Data
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("호환성 보고서").font(.title2.bold())
            Text("아래 내용만 파일로 저장합니다. 일련번호, 계정, 네트워크 주소, 로그는 포함하지 않습니다. GitHub에 직접 첨부하면 파일과 게시 계정이 공개됩니다.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(verbatim: String(decoding: data, as: UTF8.self)).font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            if failed { Text("저장할 수 없습니다. 다른 폴더를 선택해 주세요.").foregroundStyle(.primary) }
            HStack {
                Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(failed ? "다시 저장…" : "JSON 저장…", action: save).keyboardShortcut(.defaultAction)
            }.disabled(saving)
        }.padding(22).frame(width: 460, height: 440)
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "BetterMac-Compatibility.json"
        panel.allowedContentTypes = [.json]
        saving = true
        panel.begin { response in
            saving = false
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                saved()
                dismiss()
            } catch { failed = true }
        }
    }
}
