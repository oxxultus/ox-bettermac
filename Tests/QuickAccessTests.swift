import Foundation

@main
struct QuickAccessTests {
    static func main() {
        let suite = "BetterMac.LayoutTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        precondition(SetupPreferences.needsSetup(defaults))
        _ = QuickAccess(defaults: defaults)
        precondition(SetupPreferences.needsSetup(defaults)) // Quitting mid-tutorial must not count as completion.
        SetupPreferences.finish(defaults)
        precondition(!SetupPreferences.needsSetup(defaults))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "MenuBarNetworkSpeedAddedV1")
        precondition(!SetupPreferences.needsSetup(defaults)) // Existing users skip the guide.
        defaults.removePersistentDomain(forName: suite)

        var quick = QuickAccess(defaults: defaults)
        precondition(quick.visible == Feature.configurable && quick.visible.prefix(3) == [.battery, .turbine, .network])
        quick.hidden.insert(.battery)
        quick.move(.conversion, by: -1, among: quick.order)
        quick.save(to: defaults)
        let restored = QuickAccess(defaults: defaults)
        precondition(restored == quick && restored.visible.suffix(2) == [.display, .translation] && !restored.visible.contains(.battery))
        precondition(defaults.object(forKey: "DisabledFeatures") == nil && defaults.object(forKey: "MenuBarItems") == nil)
        let narrow = NotchGrid(features: Feature.configurable, screenWidth: 640)
        precondition(narrow.rows == 2 && narrow.columns == 4 && narrow.width <= 640)
        precondition(NotchGrid(features: Feature.configurable, screenWidth: 1440).columns == 7)
        precondition(NotchGrid(features: [.translation], screenWidth: 400).width == 400)
        precondition(NotchGrid(features: [], screenWidth: 640).rows == 1)
        defaults.removePersistentDomain(forName: suite)

        let desktop = MacHardware(hasInternalBattery: false, productName: "Mac mini")
        let air = MacHardware(hasInternalBattery: true, productName: "MacBook Air (13-inch)")
        let unknown = MacHardware(hasInternalBattery: true, productName: nil)
        precondition(desktop.unavailable == [.battery] && air.unavailable == [.turbine])
        precondition(unknown.unavailable.isEmpty)
        precondition(MacHardware(hasInternalBattery: true, productName: "MacBook Neo").unavailable == [.turbine])
        for product in ["Mac mini", "Mac Studio", "iMac", "Mac Pro"] {
            let mac = MacHardware(hasInternalBattery: false, productName: product)
            precondition(mac.isDesktop && mac.unavailable == [.battery])
            precondition(!Feature.sidebar(excluding: mac.unavailable).contains(.battery))
            precondition(!quick.visible.filter { !mac.unavailable.contains($0) }.contains(.battery))
        }
        precondition(!air.isDesktop && !unknown.isDesktop)
        precondition(!quick.visible.filter { !air.unavailable.contains($0) }.contains(.turbine))
        precondition(!MacHardware.isInternalBattery(["Type": "UPS", "Transport Type": "Internal"]))
        precondition(MacHardware.isInternalBattery(["Type": "InternalBattery"]))
        // Settings and Overview are permanent, including when migrating legacy preferences.
        defaults.set(false, forKey: "DisplayFeatureEnabled")
        precondition(storedDisabledFeatures(from: defaults) == [.display])
        defaults.set(["battery", "network", "unknown", "overview", "appSettings"], forKey: "DisabledFeatures")
        let hidden = storedDisabledFeatures(from: defaults).union(air.unavailable)
        precondition(Feature.sidebar(excluding: hidden) == [.overview, .caffeine, .display, .conversion, .translation])
        precondition(Feature.translation.destination(excluding: [.translation]) == .appSettings)
        precondition(Feature.network.destination(excluding: hidden) == .appSettings)
        precondition(Feature.display.destination(excluding: hidden) == .display)
        precondition(Feature.appearance.destination(excluding: hidden) == .appearance)
        precondition(!Feature.configurable.contains(.appearance))
        let allOff = Set(Feature.configurable)
        precondition(Feature.sidebar(excluding: allOff) == [.overview])
        precondition(Feature.appSettings.destination(excluding: allOff) == .appSettings)
        defaults.set([String](), forKey: "DisabledFeatures")
        precondition(storedDisabledFeatures(from: defaults).isEmpty)

        defaults.set(["brightness", "turbine"], forKey: "MenuBarItems")
        defaults.set(["brightness": 2], forKey: "MenuBarCardWidths")
        defaults.set(["display", "unknown", "display", "appSettings"], forKey: "NotchOrder")
        defaults.set(["network"], forKey: "NotchHidden")
        let upgraded = QuickAccess(defaults: defaults)
        precondition(upgraded.order.first == .display && upgraded.order.count == Feature.configurable.count)
        precondition(upgraded.visible.filter { !air.unavailable.contains($0) } == [.display, .battery, .caffeine, .conversion, .translation])
        upgraded.save(to: defaults)
        precondition(defaults.stringArray(forKey: "MenuBarItems") == ["brightness", "turbine"])
        precondition(defaults.dictionary(forKey: "MenuBarCardWidths") as? [String: Int] == ["brightness": 2])
        let oldOrder: [Feature] = [.display, .network, .conversion, .caffeine, .battery, .turbine]
        defaults.removeObject(forKey: "NotchVPNPlacementV1")
        defaults.set(oldOrder.map(\.rawValue), forKey: "NotchOrder")
        var migrated = QuickAccess(defaults: defaults)
        precondition(migrated.order == [.display, .conversion, .caffeine, .battery, .turbine, .network, .translation])
        precondition(migrated.hidden == [.network])
        precondition(migrated == QuickAccess(defaults: defaults))
        migrated.move(.network, by: -1, among: migrated.order)
        migrated.move(.translation, by: -1, among: migrated.visible)
        migrated.hidden.insert(.translation)
        migrated.save(to: defaults)
        var reload = QuickAccess(defaults: defaults)
        precondition(reload == migrated)
        precondition(!reload.visible.contains(.translation) && reload.hidden.contains(.network))
        reload.hidden.remove(.translation)
        precondition(reload.visible.suffix(2) == [.translation, .turbine])
        print("Quick access persistence, legacy preference isolation, migration, visibility and layout passed")
    }
}
