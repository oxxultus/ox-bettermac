import SwiftUI

/// The host keeps its full size throughout a fold. Interpolate only the visible outline,
/// always relative to the top center, including when the host grows during an opening.
struct NotchReveal: View, Animatable {
    var visibleHeight: CGFloat
    var radius: CGFloat
    var visibleWidth: CGFloat = 0
    var border = false

    var aperture: CGFloat = 1
    var rest: CGSize = .zero
    var glance: CGSize = .zero

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(visibleHeight, visibleWidth), .init(radius, aperture)) }
        set {
            visibleHeight = newValue.first.first
            visibleWidth = newValue.first.second
            radius = newValue.second.first
            aperture = newValue.second.second
        }
    }

    // One reversible timeline. During the middle segment only the sides move.
    static let glanceStop: CGFloat = 0.2
    static func opening(_ fraction: CGFloat, rest: CGSize, glance: CGSize, tools: CGSize) -> CGSize {
        guard fraction < 1, glance != .zero else { return tools }
        func mix(_ start: CGFloat, _ end: CGFloat, _ interval: ClosedRange<CGFloat>) -> CGFloat {
            let x = min(1, max(0, (fraction - interval.lowerBound) / (interval.upperBound - interval.lowerBound)))
            return start + (end - start) * x * x * (3 - 2 * x)
        }
        if fraction < glanceStop {
            return CGSize(width: mix(rest.width, glance.width, 0...glanceStop),
                          height: mix(rest.height, glance.height, 0...glanceStop))
        }
        return CGSize(width: mix(glance.width, tools.width, glanceStop...0.5),
                      height: mix(glance.height, tools.height, 0.5...1))
    }

    var body: some View {
        let size = Self.opening(aperture, rest: rest, glance: glance,
                                tools: CGSize(width: visibleWidth, height: visibleHeight))
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
        Group {
            if border {
                shape.strokeBorder(.black.opacity(0.14), lineWidth: 1)
            } else {
                shape
            }
        }
        .frame(width: size.width > 0 ? size.width : nil, height: size.height)
        .transaction { $0.animation = nil }
    }
}
