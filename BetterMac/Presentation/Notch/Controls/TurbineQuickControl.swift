import SwiftUI

struct TurbineQuickControl: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    var body: some View {
        Group {
            if model.fanHelperUpdateAvailable || model.fans.isEmpty || !model.fanHelperResponsive {
                Text(connectionStatus)
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.fans.count > 2 {
                ScrollView {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
            } else if compact {
                VStack(spacing: 9) {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 16) {
                    ForEach(model.fans) { fan in
                        if fan.id != model.fans.first?.id { Divider().frame(height: 70) }
                        reading(fan, small: false)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func reading(_ fan: FanReading, small: Bool) -> some View {
        HStack(spacing: small ? 9 : 22) {
            SummarySpinningFan(rpm: fan.currentRPM)
                .foregroundStyle(Color.teal)
                .frame(width: small ? 23 : 50, height: small ? 23 : 50)
                .padding(small ? 6 : 16)
                .background(Color.teal.opacity(0.09), in: Circle())
            VStack(alignment: .leading, spacing: small ? 2 : 5) {
                Text("팬 \(fan.id + 1)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(fan.currentRPM.formatted())
                        .font(.system(size: small ? 18 : 29, weight: .semibold, design: .rounded))
                    Text("RPM").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .help("팬 \(fan.id + 1) · 최대 \(fan.maximumRPM.formatted()) RPM")
    }

    private var connectionStatus: String {
        if !model.services.environment.hasTeam { return "팀 서명 빌드 필요" }
        if model.fanHelperState != .enabled { return "설정에서 팬 제어를 허용하세요" }
        if model.fanHelperUpdateAvailable { return "팬 제어 업데이트 필요" }
        return model.fanSnapshotFailureCount > 0 || model.fanHelperResponsive ? "팬 센서 응답 대기 중" : "팬 연결 확인 중"
    }
}

// Show the applied mode even if a previous preset request was rejected.
struct TurbineModeLabel: View {
    @ObservedObject var model: AppModel
    @AppStorage("SelectedFanPresetID") private var selectedPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()

    var body: some View { Text(mode) }

    private var presets: [SavedFanPreset] {
        (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? []
    }

    var mode: String {
        if model.fanControlsBusy { return "적용 중" }
        if !model.fanFeatureRequested { return "꺼짐" }
        if !model.fans.isEmpty && !model.fans.contains(where: \.controllable) { return "읽기 전용" }
        if model.fanCurveEnabled { return FanPreset.temperature.title }
        if !model.fanManualModes.values.contains(true) { return FanPreset.automatic.title }
        return presets.first(where: { $0.id == selectedPresetID })?.name
            ?? (selectedPresetID != FanPreset.automatic.rawValue ? FanPreset(rawValue: selectedPresetID)?.title : nil)
            ?? "수동"
    }
}

struct TurbinePresets: View {
    @ObservedObject var model: AppModel
    @AppStorage("SelectedFanPresetID") private var selectedPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    let columns: Int
    @State private var isApplying = false

    var body: some View {
        let presets = (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? []
        VStack(alignment: .leading, spacing: 10) {
            if isApplying || model.fanControlsBusy { ProgressView("팬 제어 적용 중…").controlSize(.small) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                presetButton(.automatic, ratio: nil)
                presetButton(.quiet, ratio: 0.25)
                presetButton(.balanced, ratio: 0.55)
                presetButton(.maximum, ratio: 1)
                presetButton(.temperature, ratio: nil)
            }
            if !presets.isEmpty {
                HStack {
                    Text("내 프리셋").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 152))], spacing: 8) {
                    ForEach(presets) { preset in
                        pickerButton(preset.name, detail: presetDescription(preset), active: selectedPresetID == preset.id) {
                            applySavedPreset(preset)
                        }
                    }
                }
            }
        }
        .disabled(!model.fanFeatureRequested || !model.fanHelperResponsive || model.fanHelperUpdateAvailable
                  || !model.fans.contains(where: \.controllable) || model.fanControlsBusy)
    }

    @ViewBuilder
    private func presetButton(_ preset: FanPreset, ratio: Double?) -> some View {
        pickerButton(preset.title, detail: nil, active: selectedPresetID == preset.rawValue) {
            selectedPresetID = preset.rawValue
            model.fanCurveEnabled = preset == .temperature
            guard preset != .temperature else {
                model.refreshThermals()
                return
            }
            isApplying = true
            model.applyFanPreset(ratio: ratio) { _ in
                isApplying = false
            }
        }
    }

    private func applySavedPreset(_ preset: SavedFanPreset) {
        selectedPresetID = preset.id
        model.fanCurveEnabled = false
        isApplying = true
        model.applyFanTargets(preset.fanTargets) { _ in
            isApplying = false
        }
    }

    private func presetDescription(_ preset: SavedFanPreset) -> String {
        let values = model.fans.compactMap { fan in preset.fanTargets[fan.id].map { "\($0.formatted())" } }
        return values.isEmpty ? "저장된 RPM 없음" : values.joined(separator: " · ") + " RPM"
    }

    private func pickerButton(_ title: String, detail: String?, active: Bool, action: @escaping () -> Void) -> some View {
        PanelOption(title: title, detail: detail, active: active, action: action)
            .disabled(isApplying)
    }
}
