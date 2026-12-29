import BetterMacDomain
import Combine
import Foundation

@MainActor
final class CompatibilityCheck: ObservableObject {
    enum Phase {
        case idle, checking, failed
        case ready(HardwareScan)
    }

    @Published private(set) var phase = Phase.idle
    var onScan: ((HardwareScan) -> Void)?
    private let queue = DispatchQueue(label: "com.bettermac.hardware-scan", qos: .utility)
    private var pending: UUID?
    private let scan: @Sendable (String) -> HardwareScan

    init(scan: @escaping @Sendable (String) -> HardwareScan) {
        self.scan = scan
    }

    func refresh() {
        guard pending == nil else { return }
        let id = UUID()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        pending = id
        phase = .checking
        queue.async { [weak self, scan] in
            let scan = scan(version)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pending == id else { return }
                self.pending = nil
                self.onScan?(scan)
                self.phase = .ready(scan)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.pending == id else { return }
            self.pending = nil
            self.phase = .failed
        }
    }
}

extension AppModel {
    func compatibilityReport(_ scan: HardwareScan) -> CompatibilityReport {
        let fault = ["복구 실패", "복구 미확인", "제어 오류"].contains { batteryHelperDiagnostic.contains($0) }
        let batteryReady = !fault && isFeatureEnabled(.battery) && chargeEnforcementAvailable && batteryHelperResponsive &&
            !batteryHelperUpdateAvailable && !batteryPolicyNeedsUpdate && !batteryHelperUpdateInProgress &&
            !batteryFeatureTransitioning && !batteryFeatureDisabling
        let fanReady = isFeatureEnabled(.turbine) && fanHelperState == .enabled && fanHelperResponsive &&
            !fanHelperUpdateAvailable && !fanHelperUpdateInProgress && !fanFeatureTransitioning &&
            !fanFeatureDisabling && !removingFanHelper && fanSnapshotFailureCount == 0
        return CompatibilityReport(hardware: scan, chargeReady: batteryReady,
            dischargeReady: batteryReady && !dischargeNeedsUpdate && !batteryHelperDiagnostic.contains("잠자기 알림을 받을 수 없어"),
            nativeLimit: nativeChargeLimitAvailable,
            observed: isProtectionActive && batteryLimitObservation.state == .observed,
            fanReady: fanReady, liveFans: fanReady ? Set(fans.map(\.id)) : [],
            controllableFans: fanReady ? Set(fans.filter(\.controllable).map(\.id)) : [])
    }
}
