import Observation
import Foundation
import NaturalLanguage

/// One in-memory draft for both windows. Only the requesting surface runs the system task.
@MainActor
@Observable
final class TextTranslation {
    enum Surface { case sidebar, notch }

    struct Request: Identifiable {
        let id = UUID()
        let surface: Surface
        let text: String
        let source: String?
        let target: String
    }

    struct Output {
        let text: String
        let source: String
        let target: String
    }

    enum Phase {
        case idle
        case translating(Request)
        case failed(String)
        case translated(Output)
    }

    var text = "" { didSet { if text != oldValue { phase = .idle } } }
    var source: String? { didSet { if source != oldValue { phase = .idle } } }
    var target: String? { didSet { if target != oldValue { phase = .idle } } }
    private(set) var phase = Phase.idle
    private(set) var languages = ["ko", "en"]
    private(set) var loadedLanguages = false

    var request: Request? {
        if case .translating(let request) = phase { return request }
        return nil
    }

    var output: Output? {
        if case .translated(let output) = phase { return output }
        return nil
    }

    var hasText: Bool { text.contains { !$0.isWhitespace } }
    var status: String {
        switch phase {
        case .idle: hasText ? "입력됨" : "텍스트 번역"
        case .translating: "번역 중"
        case .failed: "확인 필요"
        case .translated: "번역 완료"
        }
    }

    static func name(_ id: String) -> String {
        Locale(identifier: "ko").localizedString(forIdentifier: id) ?? id
    }

    func setLanguages(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        let ids = Set(identifiers)
        let first = ["ko", "en", "ja", "zh"].filter(ids.contains)
        languages = first + ids.subtracting(first).sorted {
            Self.name($0).localizedStandardCompare(Self.name($1)) == .orderedAscending
        }
        loadedLanguages = true
    }

    func clear() {
        text = ""
        phase = .idle
    }

    func cancel(on surface: Surface) {
        if request?.surface == surface { phase = .idle }
    }

    func swap() {
        guard let from = output?.source ?? source,
              let to = output?.target ?? target, from != to else { return }
        let translated = output?.text
        source = to
        target = from
        if let translated { text = translated }
    }

    func translate(on surface: Surface) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { phase = .idle; return }
        let destination = target ?? automaticTarget(for: input)
        if let source, Locale.Language(identifier: source).languageCode == Locale.Language(identifier: destination).languageCode {
            phase = .failed("원문과 다른 번역 언어를 선택하세요.")
            return
        }
        phase = .translating(Request(surface: surface, text: input, source: source, target: destination))
    }

    private func automaticTarget(for input: String) -> String {
        if let source { return source == "ko" ? "en" : "ko" }
        let sample = String(input.prefix(512))
        return NLLanguageRecognizer.dominantLanguage(for: sample) == .korean ? "en" : "ko"
    }

    func finish(_ id: UUID, output: Output) {
        guard request?.id == id else { return }
        guard output.text.contains(where: { !$0.isWhitespace }) else {
            phase = .failed("번역 결과가 비어 있습니다. 원문 언어를 선택하고 다시 시도하세요.")
            return
        }
        phase = .translated(output)
    }

    func fail(_ id: UUID, message: String) {
        guard request?.id == id else { return }
        phase = .failed(message)
    }
}
