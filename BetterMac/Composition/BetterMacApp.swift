import AppKit
import Combine
import SwiftUI
import WidgetKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?
    private var dockPolicy: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        let look = MacLook.shared
        look.applyAppearance()
        look.applyIcon()
        notch = NotchController(model: model, look: look)
        // Keep a way back into the app when the notch is off or setup is incomplete.
        dockPolicy = Publishers.CombineLatest3(model.$hideDockIcon, look.$notch, model.$needsSetup)
            .map { hide, enabled, setup in hide && enabled && !setup }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { hidden in
                let policy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
                if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
            }
        _ = AppUpdates.shared
        NSApp.servicesProvider = self
        if model.needsSetup {
            model.openFeature(.overview)
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            AppModel.shared.manageHelpers(.setup, automatic: true)
        }
    }

    @MainActor @objc(translateSelection:userData:error:)
    func translateSelection(_ pasteboard: NSPasteboard, userData: String?,
                            error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let model = AppModel.shared
        guard model.isFeatureEnabled(.translation) else {
            error.pointee = "macOS 15 이상에서 BetterMac의 일반 설정 → 기능 관리 → 번역을 켜세요."
            return
        }
        guard let text = pasteboard.string(forType: .string), text.contains(where: { !$0.isWhitespace }) else {
            error.pointee = "번역할 텍스트를 선택하세요."
            return
        }
        model.translation.text = text
        model.translation.translate(on: .sidebar)
        model.openFeature(.translation)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        AppModel.shared.resumeHelperSetupIfNeeded()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let model = AppModel.shared
        model.openFeature(model.selectedFeature)
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppModel.shared.helperBatchStage == nil ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? WidgetState.save(nil)
        WidgetCenter.shared.reloadAllTimelines()
        MacDisplays.restoreSoftwareDisplayDimming()
        try? MacSleep.setPreventSleep(false)
    }
}

@main
struct BetterMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @ObservedObject private var look = MacLook.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("BetterMac", id: "settings") {
            Group {
                if model.needsSetup {
                    ScrollView { SetupGuide().frame(maxWidth: .infinity) }
                } else { SettingsView() }
            }
                .preferredColorScheme(look.mode.scheme).tint(look.tint).accentColor(look.tint)
                .environmentObject(model)
                .frame(minWidth: 700, minHeight: 560)
                .onOpenURL { url in
                    guard let kind = WidgetState.Kind(url: url),
                          let feature = Feature(rawValue: kind.rawValue) else { return }
                    model.selectFeature(feature)
                }
        }
        .defaultSize(width: 1024, height: 758)
        .onChange(of: model.windowRequest) { _, _ in openWindow(id: "settings") }
    }
}
