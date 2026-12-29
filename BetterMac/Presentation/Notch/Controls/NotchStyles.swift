import SwiftUI

// The host window and the SwiftUI reveal must agree on the exact resting heights.
enum NotchLayout {
    static let tile: CGFloat = 106
    static let spacing: CGFloat = 10
    static let header: CGFloat = 5 + 42 + spacing
    static let grip: CGFloat = 29
    static let panelGap: CGFloat = 18
    static let disclosure: CGFloat = 48
    static let inset: CGFloat = 20
    static let controls: CGFloat = 176

    static func surfaceHeight(feature: Feature, width: CGFloat, hasMessage: Bool) -> CGFloat {
        switch feature {
        case .translation: return width < 490 ? 262 : 231
        case .conversion: return controls + (width < 540 ? 60 : 12) + (hasMessage ? 70 : 0)
        default: return controls
        }
    }
}

struct NotchHeading: View {
    let feature: Feature
    @EnvironmentObject private var controller: NotchController

    private var title: String {
        switch feature {
        case .battery: "충전 상한"
        case .turbine: "팬 속도"
        case .translation: "텍스트 번역"
        default: feature.quickTitle
        }
    }

    private var subtitle: String {
        switch feature {
        case .conversion: "원본 유지"
        case .translation: "이 Mac에서 번역"
        default: feature.title
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button { controller.open(feature) } label: {
                Label("설정", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(PanelActionStyle())
            .accessibilityLabel("\(feature.title) 설정 열기")
        }
    }
}
