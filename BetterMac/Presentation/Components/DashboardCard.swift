import SwiftUI

struct DashboardCard<Content: View>: View {
    let title: String
    let symbol: String
    let minimumHeight: CGFloat
    let isEnabled: Binding<Bool>?
    let helpText: String?
    let actionTitle: String?
    let actionSymbol: String?
    let actionDisabled: Bool
    let action: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    init(title: String, symbol: String, minimumHeight: CGFloat = 220, isEnabled: Binding<Bool>? = nil, helpText: String? = nil, actionTitle: String? = nil, actionSymbol: String? = nil, actionDisabled: Bool = false, action: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.minimumHeight = minimumHeight
        self.isEnabled = isEnabled
        self.helpText = helpText
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionDisabled = actionDisabled
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 9) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(scheme.panelAction)
                        .frame(width: 21, height: 24)
                        .accessibilityHidden(true)
                    Text(title).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                }
                if let helpText {
                    InfoTip(helpText)
                }
                Spacer()
                if let actionTitle, let action {
                    Button(action: action) {
                        Label(actionTitle, systemImage: actionSymbol ?? "arrow.right")
                    }
                    .buttonStyle(PanelActionStyle(kind: .primary))
                    .disabled(actionDisabled)
                }
                if let isEnabled {
                    Toggle("", isOn: isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("\(title) 사용")
                }
            }
            Divider()
            content
                .opacity(isEnabled?.wrappedValue == false ? 0.62 : 1)
                .disabled(isEnabled?.wrappedValue == false)
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(19)
        .modifier(PanelCardSurface())
    }
}

struct InfoTip: View {
    let text: String
    @State private var isPresented = false

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(text)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
        .accessibilityLabel("기능 설명")
        .accessibilityHint(text)
    }
}
