import SwiftUI

struct NotchDisclosure: View {
    let feature: Feature
    @ObservedObject var conversion: FileConversion
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var controller: NotchController
    @State private var hoverTask: Task<Void, Never>?
    private var compact: Bool { controller.grid.width < 540 }

    private var title: String {
        switch feature {
        case .battery: "충전 상한 프리셋"
        case .turbine: "터빈 프리셋"
        case .caffeine: "타이머 설정"
        case .display: "밝기와 디스플레이"
        case .network: model.isTestingSpeed ? "속도 측정 중 · 진행 상황" : "네트워크 및 속도 측정"
        case .translation: "번역 도구"
        case .conversion: conversion.stage == .ready ? "파일 목록 및 변환 옵션" : "저장 옵션"
        default: feature.title
        }
    }

    @ViewBuilder private var summary: some View {
        switch feature {
        case .battery:
            if model.chargeEnforcementAvailable && model.batteryProtection { Text("5% 단위 조절") }
        case .turbine: TurbineModeLabel(model: model)
        case .caffeine: Text("최대 24시간")
        case .display: Text("화면 \(model.displays.count)대")
        case .network: Text(model.ethernetConnected ? "유선 연결" : model.wifiConnected ? "Wi-Fi 연결" : "연결 안 됨")
        case .translation:
            if #available(macOS 15, *) {
                Text(model.translation.target.map(TextTranslation.name) ?? "한·영 자동")
            }
        case .conversion:
            if conversion.stage == .ready {
                if case .image(let format) = conversion.target {
                    let size = switch conversion.resize {
                    case .original: "원본"
                    case .edge: "긴 변 \(conversion.longEdge) px"
                    case .percent: "\(conversion.percent)%"
                    }
                    let quality = conversion.capped ? "\(conversion.limitKB) KB 이하" : "품질 \(Int(conversion.quality))%"
                    Text(format == .png ? size : "\(size) · \(quality)")
                } else {
                    Text(conversion.combining ? "하나로 합치기" : conversion.target.title)
                }
            } else { Text(conversion.folder.lastPathComponent) }
        default: EmptyView()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                hoverTask?.cancel()
                controller.pressDisclosure()
            } label: {
                HStack(spacing: 12) {
                    Text(title).font(.system(size: 14, weight: .semibold)).fixedSize()
                    Spacer(minLength: 0)
                    summary.font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    NotchChevron(open: controller.expanded && controller.folding == nil).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).frame(height: NotchLayout.disclosure)
                .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.11)).frame(height: 1) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title + (controller.expanded ? " 접기" : " 펼치기"))
            .onHover { inside in
                hoverTask?.cancel()
                guard inside, !controller.expanded else { return }
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled, controller.selected == feature, controller.folding == nil else { return }
                    controller.setExpanded(true)
                }
            }
            .onDisappear { hoverTask?.cancel() }

            if controller.expanded {
                ScrollView {
                    details
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6).padding(.bottom, 20)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            controller.fitDetails($0, for: feature)
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: controller.detailHeight)
                .allowsHitTesting(controller.folding == nil)
                .transition(.identity)
            }
        }
        .padding(.horizontal, compact ? 12 : NotchLayout.inset)
    }

    @ViewBuilder private var details: some View {
        switch feature {
        case .battery:
            if model.chargeEnforcementAvailable && model.batteryProtection {
                let limits = model.allowChargeLimitsBelow80 ? [50, 60, 65, 70, 75, 80, 90, 100] : [80, 85, 90, 95, 100]
                choices(limits, current: Int(model.chargeLimit)) { model.chargeLimit = Double($0) }
                    .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress ||
                              model.batteryPolicyNeedsUpdate || model.calibrationMode)
            } else {
                Text("볼트에서 충전 보호와 제어 권한을 확인하세요.").foregroundStyle(.secondary)
            }
        case .turbine: TurbinePresets(model: model, columns: controller.grid.width < 602 ? 3 : 5)
        case .caffeine: CaffeineView(inline: true)
        case .display:
            VStack(spacing: 16) {
                choices([10, 25, 50, 75, 100], current: Int(model.brightness.rounded())) {
                    model.setDisplayBrightness(displayID: model.displayID, percent: Double($0))
                }.disabled(model.displayID == 0)
                if model.displays.count > 1 {
                    Divider()
                    HStack {
                        Text("조절할 화면").font(.headline)
                        Spacer(minLength: 12)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 8) {
                            ForEach(model.displays) { display in
                                PanelOption(title: display.name, active: display.displayID == model.displayID) {
                                    model.selectDisplay(display.displayID)
                                }
                            }
                        }.frame(maxWidth: min(CGFloat(model.displays.count) * 178, 550))
                    }
                }
            }
        case .network:
            SummaryNetworkCard(model: model, compact: controller.grid.width < 740)
        case .translation:
            HStack(spacing: 12) {
                Text("한·영 자동은 한국어를 영어로, 다른 언어를 한국어로 번역합니다.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { controller.open(.translation) } label: {
                    Label("앱에서 열기", systemImage: "arrow.up.right")
                }.buttonStyle(PanelActionStyle()).fixedSize().disabled(model.translation.request != nil)
            }
        case .conversion:
            VStack(alignment: .leading, spacing: 14) {
                if !conversion.files.isEmpty {
                    ConversionFileList(conversion: conversion)
                    if conversion.stage == .finished && !conversion.problems.isEmpty {
                        Button(conversion.combining ? "합칠 목록 수정" : "저장하지 못한 파일 다시 선택") {
                            conversion.editUnfinished()
                        }
                    }
                }
                if conversion.stage == .ready {
                    ConversionOptions(conversion: conversion)
                    Divider()
                }
                HStack {
                    Text("저장 위치").font(.headline)
                    Label(conversion.folder == .downloadsDirectory ? "다운로드" : conversion.folder.lastPathComponent, systemImage: "folder")
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(conversion.folder.path(percentEncoded: false))
                    Spacer(minLength: 0)
                    Button { conversion.choose() } label: { Label(conversion.stage == .ready ? "파일 추가" : "파일 선택", systemImage: "plus") }
                        .fixedSize()
                    Button { conversion.choose(directory: true) } label: { Label("폴더 변경", systemImage: "folder") }
                        .fixedSize()
                }.buttonStyle(PanelActionStyle())
            }.disabled(conversion.isPicking || conversion.stage == .running)
        default: EmptyView()
        }
    }

    private func choices(_ values: [Int], current: Int, apply: @escaping (Int) -> Void) -> some View {
        let usable = max(1, Int((controller.grid.width - 62) / 72))
        let rows = (values.count + usable - 1) / usable
        let columns = (values.count + rows - 1) / rows
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 8) {
            ForEach(values, id: \.self) { value in
                PanelOption(title: "\(value)%", active: current == value) {
                    if current != value { apply(value) }
                }
            }
        }
    }
}
