import SwiftUI

/// One continuous surface for the panel and its controls. The outer reveal still
/// owns the top-anchored silhouette, including during an interrupted close.
struct NotchGlass: View {
    let enabled: Bool
    let scheme: ColorScheme
    var radius: CGFloat = 26
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
        let dark = scheme == .dark
        Group {
            if !enabled || reduceTransparency || contrast == .increased {
                shape.fill(scheme.notchSurface)
            } else if #available(macOS 26, *) {
                // Keep text readable even while the window server prepares the backdrop.
                shape.fill(scheme.notchSurface.opacity(dark ? 0.40 : 0.34))
                    .glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
                    .overlay { shape.fill(scheme.notchSurface.opacity(0.38)) }
                    .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1) }
            }
        }
        .environment(\.colorScheme, scheme)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
