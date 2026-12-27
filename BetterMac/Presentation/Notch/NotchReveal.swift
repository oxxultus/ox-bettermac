import SwiftUI

/// The host keeps its full size throughout a fold. Interpolate only the visible outline,
/// always relative to the top center, including when the host grows during an opening.
struct NotchReveal: View, Animatable {
    var visibleHeight: CGFloat
    var radius: CGFloat
    var visibleWidth: CGFloat = 0
    var border = false

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(visibleHeight, .init(visibleWidth, radius)) }
        set {
            visibleHeight = newValue.first
            visibleWidth = newValue.second.first
            radius = newValue.second.second
        }
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
        Group {
            if border {
                shape.strokeBorder(.black.opacity(0.14), lineWidth: 1)
            } else {
                shape
            }
        }
        .frame(width: visibleWidth > 0 ? visibleWidth : nil, height: visibleHeight)
        .transaction { $0.animation = nil }
    }
}
