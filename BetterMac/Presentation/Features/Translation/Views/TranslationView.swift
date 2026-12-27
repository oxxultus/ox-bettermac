import SwiftUI

@available(macOS 15, *)
struct TranslationView: View {
    let translation: TextTranslation

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard(title: "텍스트 번역", symbol: Feature.translation.symbol, minimumHeight: 0) {
                TranslationControls(translation: translation, surface: .sidebar)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("한·영 자동은 한국어를 영어로, 다른 언어를 한국어로 번역합니다.", systemImage: "character.bubble")
                Label("다른 앱에서 문장을 선택한 뒤 서비스 → BetterMac으로 번역을 선택하세요.", systemImage: "cursorarrow.click")
                Label("이 Mac에서 번역합니다. 처음 사용하는 언어는 다운로드가 필요할 수 있습니다.", systemImage: "lock")
            }
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@available(macOS 15, *)
struct TranslationControls: View {
    @Bindable var translation: TextTranslation
    let surface: TextTranslation.Surface
    @FocusState private var editing: Bool
    @State private var copied = false
    @State private var clipboardError: String?
    private var notch: Bool { surface == .notch }

    var body: some View {
        VStack(spacing: notch ? 8 : 14) {
            languageRow
            if notch {
                HStack(spacing: 10) { input; result }
            } else {
                GeometryReader { proxy in
                    let layout = proxy.size.width < 536 ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
                    layout { input; result }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .frame(height: 235)
            }
            actions
        }
        .foregroundStyle(.primary)
        .background {
            if let request = translation.request, request.surface == surface {
                MacTranslation(model: translation, request: request).id(request.id)
            }
        }
        .task {
            editing = true
            if !translation.loadedLanguages {
                let languages = await MacTranslation.languages()
                if !Task.isCancelled { translation.setLanguages(languages) }
            }
        }
        .onDisappear { translation.cancel(on: surface) }
        .onChange(of: translation.output?.text) { _, _ in copied = false }
        .alert("클립보드", isPresented: Binding(get: { clipboardError != nil }, set: { if !$0 { clipboardError = nil } })) {
            Button("확인") { clipboardError = nil }
        } message: { Text(clipboardError ?? "") }
    }

    private var languageRow: some View {
        HStack(spacing: 8) {
            languageMenu("원문 언어", value: $translation.source, auto: "자동 감지", detected: translation.output?.source)
            Button { translation.swap() } label: {
                Image(systemName: "arrow.left.arrow.right").frame(width: 28, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(translation.output == nil && (translation.source == nil || translation.target == nil || translation.source == translation.target))
            .accessibilityLabel("언어 바꾸기").help("번역 결과를 원문으로 바꾸고 언어 전환")
            languageMenu("번역 언어", value: $translation.target, auto: "한·영 자동", detected: translation.output?.target)
        }
    }

    private func languageMenu(_ label: String, value: Binding<String?>, auto: String, detected: String?) -> some View {
        let selection = value.wrappedValue ?? detected
        let title = selection.map(TextTranslation.name) ?? auto
        return Menu {
            Picker(label, selection: value) {
                Text(auto).tag(String?.none)
                Divider()
                ForEach(translation.languages, id: \.self) { code in
                    Text(TextTranslation.name(code)).tag(Optional(code))
                }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(value.wrappedValue == nil && detected != nil ? title + " · 자동" : title)
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            .font(.system(size: notch ? 13 : 14, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 24)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .tint(.primary).accentColor(.primary)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(label).accessibilityValue(title)
        .help(label + " · " + title)
    }

    private var input: some View {
        TextEditor(text: $translation.text)
            .scrollContentBackground(.hidden)
            .focused($editing)
            .accessibilityLabel("번역할 원문")
            .overlay(alignment: .topLeading) {
                if translation.text.isEmpty {
                    Text(notch ? "번역할 문장 입력" : "문장을 입력하거나 붙여넣으세요.")
                        .foregroundStyle(.secondary).padding(.leading, 5)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .font(.system(size: notch ? 13 : 16))
            .padding(.horizontal, notch ? 5 : 10).padding(.vertical, notch ? 8 : 14)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(editing ? Color.accentColor.opacity(0.65) : .primary.opacity(0.12))
                    .allowsHitTesting(false)
            }
    }

    private var result: some View {
        ScrollView {
            Group {
                switch translation.phase {
                case .idle:
                    Text(notch ? "번역 결과" : "번역한 문장이 여기에 표시됩니다.")
                        .foregroundStyle(.secondary)
                case .translating:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("번역 중…").foregroundStyle(.secondary)
                    }
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout)
                case .translated(let output):
                    Text(verbatim: output.text).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(notch ? 8 : 14)
        }
        .id(translation.request?.id)
        .font(.system(size: notch ? 13 : 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("번역 결과")
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button(action: paste) {
                Label("붙여넣고 번역", systemImage: "doc.on.clipboard")
            }
            .help("클립보드의 텍스트로 원문을 바꾸고 바로 번역")
            Button { translation.clear(); editing = true } label: {
                Image(systemName: "xmark.circle").frame(width: 22, height: 22)
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .disabled(translation.text.isEmpty)
            .accessibilityLabel("원문과 번역 결과 지우기").help("모두 지우기")
            Spacer(minLength: 0)
            Button(action: copy) {
                Label(copied ? "복사됨" : "복사", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .disabled(translation.output == nil)
            .accessibilityLabel("번역 결과 복사")
            .task(id: copied) {
                guard copied else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                copied = false
            }
            if let request = translation.request {
                Button("취소") { translation.cancel(on: request.surface) }
            } else {
                Button {
                    translation.translate(on: surface)
                } label: {
                    if case .failed = translation.phase { Text("다시 시도") }
                    else { Text(notch ? "번역" : "번역  ⌘↩") }
                }
                .accessibilityLabel("번역")
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!translation.hasText)
            }
        }
        .controlSize(.regular)
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string), text.contains(where: { !$0.isWhitespace }) else {
            clipboardError = "복사한 텍스트가 없습니다. 문장을 복사한 뒤 다시 시도하세요."
            return
        }
        translation.text = text
        translation.translate(on: surface)
    }

    private func copy() {
        guard let output = translation.output else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(output.text, forType: .string)
        if !copied { clipboardError = "복사하지 못했습니다. 번역 결과를 선택해 직접 복사하세요." }
    }
}
