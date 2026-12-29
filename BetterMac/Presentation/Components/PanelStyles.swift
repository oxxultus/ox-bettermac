import SwiftUI

extension ColorScheme {
    var panelCard: Color { self == .light ? .white : Color(rgb: 0x25272C) }
    var panelAction: Color { Color(rgb: self == .light ? 0x155ACF : 0xBBDAFF) }
}

struct PanelCardSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content.background(scheme.panelCard, in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.38 : 0.11)).allowsHitTesting(false) }
    }
}

struct PanelActionStyle: ButtonStyle {
    enum Kind { case normal, primary, stop, selected }
    var kind: Kind = .normal
    var expand = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let accent = scheme.panelAction
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let fg: Color = switch kind {
        case .primary: accent.ink
        case .normal: .primary
        case .stop: Color(rgb: scheme == .dark ? 0xFF9892 : 0xB42B29)
        case .selected: accent
        }
        let bg: Color = switch kind {
        case .normal: .clear
        case .primary: accent
        case .stop: fg.opacity(0.09)
        case .selected: accent.opacity(0.12)
        }
        let border = kind == .selected ? accent.opacity(0.55) : Color.primary.opacity(contrast == .increased ? 0.45 : 0.16)
        HStack(spacing: 5) {
            if kind == .selected {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).accessibilityHidden(true)
            }
            configuration.label
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(fg)
        .padding(.horizontal, expand ? 6 : 14)
        .frame(maxWidth: expand ? .infinity : nil, minHeight: 34)
        .background(bg, in: shape)
        .background(Color.primary.opacity(hovered && enabled ? 0.06 : 0), in: shape)
        .overlay { shape.strokeBorder(border, lineWidth: kind == .normal || kind == .selected ? 1 : 0) }
        .contentShape(shape)
        .opacity(!enabled ? 0.48 : configuration.isPressed ? 0.7 : 1)
        .onHover { hovered = $0 }
    }
}

struct PanelOption: View {
    let title: String
    var detail: String? = nil
    let active: Bool
    var expand = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if let detail { Text(detail).font(.caption).monospacedDigit().lineLimit(1) }
            }
            .padding(.vertical, detail == nil ? 0 : 6)
        }
        .buttonStyle(PanelActionStyle(kind: active ? .selected : .normal, expand: expand))
        .accessibilityAddTraits(active ? .isSelected : [])
        .help([title, detail].compactMap { $0 }.joined(separator: " · "))
    }
}

/// Sections change only the content presented, never the enabled feature or its policy.
struct PanelTabs<ID: Hashable>: View {
    let items: [(ID, String)]
    @Binding var selection: ID
    @Environment(\.colorScheme) private var scheme

    init(_ items: [(ID, String)], selection: Binding<ID>) {
        self.items = items
        _selection = selection
    }

    init(selection: Binding<ID>) where ID: CaseIterable & RawRepresentable, ID.RawValue == String {
        self.init(ID.allCases.map { ($0, $0.rawValue) }, selection: selection)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal) { row }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.12)).frame(height: 1) }
    }

    private var row: some View {
        HStack(spacing: 20) {
            ForEach(items, id: \.0) { id, title in
                let active = id == selection
                Button { selection = id } label: {
                    Text(title).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                        .lineLimit(1).padding(.horizontal, 5).frame(height: 42)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(active ? scheme.panelAction : Color.clear).frame(height: 3)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}
