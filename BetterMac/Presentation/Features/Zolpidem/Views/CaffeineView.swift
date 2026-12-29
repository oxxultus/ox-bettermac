import SwiftUI

struct CaffeineView: View {
    var inline = false
    @EnvironmentObject private var model: AppModel
    @State private var customHours = "1"
    @State private var customMinutes = "0"

    private var parsedMinutes: Int? {
        guard let hours = Int(customHours), let minutes = Int(customMinutes),
              (0...24).contains(hours), (0...59).contains(minutes) else { return nil }
        let total = hours * 60 + minutes
        return (1...1440).contains(total) ? total : nil
    }

    private var configuredMinutes: Int? {
        guard model.preventSleep,
              let start = model.preventSleepStartedAt,
              let end = model.preventSleepUntil else { return nil }
        return Int((end.timeIntervalSince(start) / 60).rounded())
    }

    private func isActive(_ duration: SleepPreventionDuration) -> Bool {
        configuredMinutes == duration.rawValue
    }

    var body: some View {
        if inline {
            inlineEditor
        } else {
            VStack(spacing: 18) {
                DashboardCard(title: "잠자기 방지", symbol: "cup.and.saucer", minimumHeight: 0) {
                    ViewThatFits(in: .horizontal) {
                        SummaryTimerCard(model: model, compact: false).frame(minWidth: 545)
                        SummaryTimerCard(model: model, compact: true)
                    }
                }
                DashboardCard(title: "타이머 설정", symbol: "clock", minimumHeight: 0,
                              helpText: "시간 버튼을 누르면 즉시 시작합니다. 최대 24시간까지 설정할 수 있습니다.") {
                    inlineEditor
                }
                if MacHardware.current.hasInternalBattery {
                    DashboardCard(title: "덮개 설정", symbol: "laptopcomputer", minimumHeight: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: $model.preventSleepWithLidClosed) {
                                Text("화면을 닫아도 잠자기 방지").font(.body.weight(.medium))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.toggleStyle(.switch)
                            if model.preventSleepWithLidClosed {
                                if model.batteryHelperUpdateInProgress {
                                    Text(model.batteryHelperUpdateStage)
                                } else if !model.lidTimerSupported {
                                    Text("덮개를 닫은 상태에서 사용하려면 전원 제어를 허용하세요.")
                                    if model.batteryHelperState == .requiresApproval {
                                        Button("시스템 설정에서 승인") { model.services.environment.openApprovalSettings() }
                                    } else if model.services.environment.hasTeam {
                                        let installed = model.batteryHelperState == .enabled
                                        Button(installed ? "전원 제어 업데이트" : "전원 제어 연결") {
                                            if installed { model.reinstallBatteryHelper() }
                                            else { model.installBatteryHelper() }
                                        }
                                        .disabled(model.batteryFeatureTransitioning || model.fanHelperUpdateInProgress)
                                    } else {
                                        Text("팀 서명된 BetterMac을 설치해 주세요.")
                                    }
                                }
                                Text("타이머가 켜진 동안 수동 잠자기도 제한될 수 있습니다. 가방에 넣기 전에 타이머를 꺼 주세요.")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("켜 두면 타이머가 작동할 때만 적용됩니다.").foregroundStyle(.secondary)
                            }
                            if !model.lidTimerMessage.isEmpty {
                                Text(model.lidTimerMessage).fontWeight(.medium)
                            }
                        }
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var inlineEditor: some View {
        VStack(alignment: .leading, spacing: 15) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) { inlineDurations }.frame(minWidth: 605)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
                    inlineDurations
                }
            }
            Divider()
            HStack(spacing: 9) {
                Text("사용자 지정").font(.headline)
                Spacer(minLength: 0)
                inlineField("시간", text: $customHours)
                inlineField("분", text: $customMinutes)
                Button("적용") { applyDuration() }
                    .buttonStyle(PanelActionStyle(kind: .primary))
                    .disabled(parsedMinutes == nil)
            }
            if parsedMinutes == nil {
                Text("1분부터 24시간까지 설정하세요. 분은 0~59로 입력하세요.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var inlineDurations: some View {
        ForEach(SleepPreventionDuration.allCases) { duration in
            PanelOption(title: duration.title, active: isActive(duration)) {
                model.startPreventSleep(minutes: duration.rawValue)
            }
        }
    }

    private func inlineField(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 5) {
            TextField("00", text: text).textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center).monospacedDigit().controlSize(.large)
                .frame(width: 54).accessibilityLabel(label)
                .onSubmit { applyDuration() }
            Text(label).foregroundStyle(.secondary)
        }
    }

    private func applyDuration() {
        guard let parsedMinutes else { return }
        model.startPreventSleep(minutes: parsedMinutes)
    }
}
