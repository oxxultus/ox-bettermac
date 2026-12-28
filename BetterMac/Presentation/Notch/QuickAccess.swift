import Foundation

struct QuickAccess: Equatable {
    private static let vpnPlacement = "NotchVPNPlacementV1"
    private(set) var order: [Feature]
    var hidden: Set<Feature>
    var visible: [Feature] { order.filter { !hidden.contains($0) } }

    init(defaults: UserDefaults) {
        let saved = (defaults.stringArray(forKey: "NotchOrder") ?? []).compactMap(Feature.init)
        var seen = Set<Feature>()
        order = (saved + Feature.configurable).filter { $0.canDisable && seen.insert($0).inserted }
        hidden = Set((defaults.stringArray(forKey: "NotchHidden") ?? []).compactMap(Feature.init))
        // Migrate once. Subsequent moves, even away from Turbine, are deliberate.
        if !saved.isEmpty, !defaults.bool(forKey: Self.vpnPlacement) {
            order.removeAll { $0 == .network }
            if let index = order.firstIndex(of: .turbine) { order.insert(.network, at: index + 1) }
            saveOrder(to: defaults)
        }
    }

    private func saveOrder(to defaults: UserDefaults) {
        defaults.set(true, forKey: Self.vpnPlacement)
        defaults.set(order.map(\.rawValue), forKey: "NotchOrder")
    }

    func save(to defaults: UserDefaults) {
        saveOrder(to: defaults)
        defaults.set(hidden.map(\.rawValue).sorted(), forKey: "NotchHidden")
    }

    mutating func move(_ feature: Feature, by offset: Int, among features: [Feature]) {
        guard let index = features.firstIndex(of: feature), features.indices.contains(index + offset),
              let from = order.firstIndex(of: feature), let to = order.firstIndex(of: features[index + offset]) else { return }
        order.swapAt(from, to)
    }
}

struct NotchGrid: Equatable {
    let features: [Feature]
    let columns: Int
    var rows: Int { max(1, (features.count + columns - 1) / columns) }
    let width: CGFloat

    init(features: [Feature], screenWidth: CGFloat) {
        self.features = features
        let count = max(1, features.count)
        let capacity = max(1, Int((screenWidth - 34) / 122))
        let rowCount = (count + capacity - 1) / capacity
        columns = (count + rowCount - 1) / rowCount
        width = min(screenWidth, CGFloat(max(4, columns) * 122 + 34))
    }
}
