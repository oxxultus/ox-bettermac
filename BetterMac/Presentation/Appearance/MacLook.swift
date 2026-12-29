import SwiftUI

enum WindowTone: String, CaseIterable {
    case system = "시스템 설정", light = "라이트", black = "블랙"
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .black: .dark }
    }
}

extension ColorScheme {
    // The split-view sidebar can inherit the system's vibrancy and tint even
    // when BetterMac forces its own light or black appearance.
    var sidebarInk: Color { self == .dark ? Color(rgb: 0xF3F5F9) : Color(rgb: 0x19202B) }
    var sidebarSecondary: Color { self == .dark ? Color(rgb: 0xB9C1D1) : Color(rgb: 0x515C6D) }
    var sidebarSurface: Color { Color(rgb: self == .dark ? 0x1A1C23 : 0xEEF1F5) }

    var notchSurface: Color { self == .dark ? Color(rgb: 0x07080B) : Color(rgb: 0xF7F8FA) }

    /// Keep the original swatch on decorative surfaces. Foreground controls
    /// need contrast even with a near-white custom tint or a near-black tint.
    func controlTint(rgb: Int) -> Color {
        let base = [16, 8, 0].map { Double((rgb >> $0) & 255) / 255 }
        let end = self == .light ? 0.0 : 1.0
        for step in 0...10 {
            let c = base.map { $0 + (end - $0) * Double(step) / 10 }
            let linear = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
            if self == .light ? luminance <= 0.16 : luminance >= 0.34 {
                return Color(.sRGB, red: c[0], green: c[1], blue: c[2])
            }
        }
        return sidebarInk
    }

    func notchTint(_ accent: Color) -> Color {
        guard self == .light, let ink = NSColor(accent).blended(withFraction: 0.38, of: .black) else { return accent }
        return Color(nsColor: ink)
    }
}

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var ink: Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return .primary }
        return c.redComponent * 0.299 + c.greenComponent * 0.587 + c.blueComponent * 0.114 > 0.55 ? .black : .white
    }
}

@MainActor
final class MacLook: ObservableObject {
    static let shared = MacLook()
    static let swatches = [0x88CCFF, 0x78EBD5, 0xB3ACFF, 0xF8C78A, 0xEDF1F9]
    static let names = ["하늘", "민트", "라벤더", "살구", "실버"]
    static let finishes = ["티타늄", "앰버", "제이드", "코랄", "라임", "오키드"]
    @Published var mode = WindowTone(rawValue: UserDefaults.standard.string(forKey: "WindowTone") ?? "") ?? .black {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "WindowTone"); applyAppearance() }
    }
    @Published var accent = UserDefaults.standard.object(forKey: "AccentRGB") as? Int ?? 0x88CCFF {
        didSet { UserDefaults.standard.set(accent, forKey: "AccentRGB") }
    }
    @Published var icon = UserDefaults.standard.string(forKey: "RobotIcon") ?? "D1" {
        didSet { UserDefaults.standard.set(icon, forKey: "RobotIcon"); applyIcon() }
    }
    @Published var quick = QuickAccess(defaults: .standard) {
        didSet { quick.save(to: .standard) }
    }
    @Published var notch = storedBool("NotchEnabled", default: true) {
        didSet { UserDefaults.standard.set(notch, forKey: "NotchEnabled") }
    }
    @Published var glass = storedBool("NotchGlass", default: true) {
        didSet { UserDefaults.standard.set(glass, forKey: "NotchGlass") }
    }
    @Published var eyes = storedBool("NotchEyes", default: true) {
        didSet { UserDefaults.standard.set(eyes, forKey: "NotchEyes") }
    }
    @Published var screen = UserDefaults.standard.string(forKey: "NotchScreen") ?? "" {
        didSet { UserDefaults.standard.set(screen, forKey: "NotchScreen") }
    }

    var tint: Color { Color(rgb: accent) }
    func image(_ id: String) -> NSImage {
        NSImage(named: id == "D1" ? "AppIcon" : "Robot" + id) ?? Bundle.main.bundleURL.icon
    }

    func applyAppearance() {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .black: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
    func applyIcon() { NSApp.applicationIconImage = image(icon) }
}

private extension URL {
    var icon: NSImage { NSWorkspace.shared.icon(forFile: path) }
}

extension NSScreen {
    var notchIdentifier: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
}
