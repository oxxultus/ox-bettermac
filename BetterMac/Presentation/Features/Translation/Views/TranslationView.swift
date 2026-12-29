import SwiftUI

@available(macOS 15, *)
struct TranslationView: View {
    let translation: TextTranslation

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashboardCard(title: "텍스트 번역", symbol: Feature.translation.symbol, minimumHeight: 0) {
                TranslationControls(translation: translation, surface: .sidebar)
            }
            DashboardCard(title: "번역 도구", symbol: "slider.horizontal.3", minimumHeight: 0) {
                Label("한·영 자동은 한국어를 영어로, 다른 언어를 한국어로 번역합니다.", systemImage: "character.bubble")
                Label("다른 앱에서 문장을 선택한 뒤 서비스 → BetterMac으로 번역을 선택하세요.", systemImage: "cursorarrow.click")
                Label("언어를 선택한 뒤 필요한 언어팩을 먼저 받으세요. 설치한 언어는 오프라인으로 번역합니다.", systemImage: "lock")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@available(macOS 15, *)
struct TranslationControls: View {
    @Bindable var translation: TextTranslation
    let surface: TextTranslation.Surface
    @Environment(\.colorScheme) private var scheme
    @FocusState private var editing: Bool
    @State private var copied = false
    @State private var clipboardError: String?
    private var notch: Bool { surface == .notch }

    var body: some View {
        VStack(spacing: notch ? 8 : 14) {
            if notch {
                panes(narrow: false)
            } else {
                GeometryReader { proxy in
                    panes(narrow: proxy.size.width < 510)
                }
                .frame(height: 258)
            }
            actions
        }
        .foregroundStyle(.primary)
        .background {
            if let request = translation.request, request.surface == surface {
                MacTranslation(model: translation, request: request).id(request.id).allowsHitTesting(false)
            }
        }
        .task {
            editing = true
            if !translation.loadedLanguages {
                let languages = await MacTranslation.languages()
                if !Task.isCancelled { translation.setLanguages(languages) }
            }
        }
        .task(id: translation.draft) {
            if translation.hasText {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
            if !Task.isCancelled { translation.inspect(on: surface) }
        }
        .onDisappear { translation.cancel(on: surface) }
        .onChange(of: translation.output?.text) { _, _ in copied = false }
        .alert("클립보드", isPresented: Binding(get: { clipboardError != nil }, set: { if !$0 { clipboardError = nil } })) {
            Button("확인") { clipboardError = nil }
        } message: { Text(clipboardError ?? "") }
    }

    private func panes(narrow: Bool) -> some View {
        let layout = narrow ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 5))
        return layout {
            pane(isSource: true) { input }
            Button { translation.swap() } label: {
                Image(systemName: narrow ? "arrow.up.arrow.down" : "arrow.left.arrow.right").frame(width: 28, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(translation.output == nil && (translation.source == nil || translation.target == nil || translation.source == translation.target))
            .accessibilityLabel("언어 바꾸기").help("번역 결과를 원문으로 바꾸고 언어 전환")
            pane(isSource: false) { result }
        }
    }

    private func pane(isSource: Bool, @ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if isSource {
                    languageMenu("원문 언어", value: $translation.source, auto: "자동 감지", detected: translation.output?.source)
                } else {
                    languageMenu("번역 언어", value: $translation.target, auto: "한·영 자동", detected: translation.output?.target)
                }
            }
            .padding(.horizontal, notch ? 10 : 14).padding(.top, notch ? 6 : 10)
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isSource ? Color.primary.opacity(0.03) : scheme.panelAction.opacity(0.07), in: shape)
        .overlay {
            shape.strokeBorder(isSource && editing ? scheme.panelAction.opacity(0.75) : Color.primary.opacity(0.12))
                .allowsHitTesting(false)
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
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .tint(.primary).accentColor(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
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
    }

    private var result: some View {
        ScrollView {
            Group {
                switch translation.phase {
                case .idle:
                    Text(notch ? "번역 결과" : "번역한 문장이 여기에 표시됩니다.")
                        .foregroundStyle(.secondary)
                case .ready(let job):
                    Label(job.pair + " · 설치됨", systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(.secondary)
                case .needsDownload(let job):
                    VStack(alignment: .leading, spacing: 5) {
                        Label(job.pair, systemImage: "arrow.down.circle").fontWeight(.medium)
                        Text("먼저 언어팩을 다운로드하세요.").font(.callout)
                    }
                case .unsupported(let job):
                    Text(job.pair + " 조합은 지원되지 않습니다. 다른 언어를 선택하세요.").font(.callout)
                case .checking, .downloading:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(translation.downloading ? "언어팩 다운로드 중…" : "언어팩 확인 중…")
                    }.font(.callout)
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
        .accessibilityLabel("번역 결과")
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: paste) {
                ViewThatFits(in: .horizontal) {
                    Label("붙여넣기", systemImage: "doc.on.clipboard").fixedSize()
                    Image(systemName: "doc.on.clipboard")
                }
            }
            .accessibilityLabel("붙여넣기")
            .help("클립보드의 텍스트를 원문에 붙여넣기")
            Button { translation.clear(); editing = true } label: {
                ViewThatFits(in: .horizontal) {
                    Label("지우기", systemImage: "xmark").fixedSize()
                    Image(systemName: "xmark")
                }
            }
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
            switch translation.phase {
            case .checking(let job), .translating(let job), .downloading(let job):
                Button("취소") { translation.cancel(on: job.surface) }
            case .needsDownload(let job):
                Button(notch ? "언어팩 받기" : "언어팩 다운로드") { translation.download(on: surface) }
                    .buttonStyle(PanelActionStyle(kind: .primary))
                    .help(job.pair + " 언어팩을 macOS에서 다운로드")
            case .ready, .translated:
                Button(notch ? "번역" : "번역  ⌘↩") { translation.translate(on: surface) }
                    .accessibilityLabel("번역")
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(PanelActionStyle(kind: .primary))
                    .disabled(!translation.hasText)
            case .unsupported, .idle, .failed:
                Button("언어 확인") { translation.recheck(on: surface) }
            }
        }
        .buttonStyle(PanelActionStyle())
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string), text.contains(where: { !$0.isWhitespace }) else {
            clipboardError = "복사한 텍스트가 없습니다. 문장을 복사한 뒤 다시 시도하세요."
            return
        }
        translation.text = text
    }

    private func copy() {
        guard let output = translation.output else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(output.text, forType: .string)
        if !copied { clipboardError = "복사하지 못했습니다. 번역 결과를 선택해 직접 복사하세요." }
    }
}
