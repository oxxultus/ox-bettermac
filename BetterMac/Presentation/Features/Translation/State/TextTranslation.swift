import Observation
import Foundation
import NaturalLanguage

/// One in-memory draft for both windows. Only the requesting surface runs the system task.
@MainActor
@Observable
final class TextTranslation {
    enum Surface { case sidebar, notch }

    enum Intent { case inspect, download, translate }
    enum Availability { case installed, downloadable, unsupported }

    struct Request: Identifiable {
        let intent: Intent
        let id = UUID()
        let surface: Surface
        let text: String
        let source: String
        let target: String

        var pair: String { TextTranslation.name(source) + " → " + TextTranslation.name(target) }
    }

    struct Output {
        let text: String
        let source: String
        let target: String
    }

    enum Phase {
        case idle
        case checking(Request)
        case needsDownload(Request)
        case downloading(Request)
        case ready(Request)
        case unsupported(Request)
        case translating(Request)
        case failed(String)
        case translated(Output)
    }

    private(set) var draft = UUID()
    private func invalidate() {
        phase = .idle
        draft = UUID()
    }

    var text = "" { didSet { if text != oldValue { invalidate() } } }
    var source: String? { didSet { if source != oldValue { invalidate() } } }
    var target: String? { didSet { if target != oldValue { invalidate() } } }
    private(set) var phase = Phase.idle
    private(set) var languages = ["ko", "en"]
    private(set) var loadedLanguages = false

    var request: Request? {
        switch phase {
        case .checking(let request), .translating(let request), .downloading(let request): request
        default: nil
        }
    }

    var translating: Bool {
        if case .translating = phase { return true }
        return false
    }

    var downloading: Bool {
        if case .downloading = phase { return true }
        return false
    }

    var output: Output? {
        if case .translated(let output) = phase { return output }
        return nil
    }

    var hasText: Bool { text.contains { !$0.isWhitespace } }
    var status: String {
        switch phase {
        case .idle: hasText ? "입력됨" : "텍스트 번역"
        case .checking: "언어 확인 중"
        case .ready: "번역 준비됨"
        case .needsDownload: "다운로드 필요"
        case .downloading: "다운로드 중"
        case .unsupported: "미지원 언어"
        case .translating: "번역 중"
        case .failed: "확인 필요"
        case .translated: "번역 완료"
        }
    }

    nonisolated static func name(_ id: String) -> String {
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
        guard let request, request.surface == surface else { return }
        phase = downloading ? .needsDownload(request) : .idle
    }

    func swap() {
        guard let from = output?.source ?? source,
              let to = output?.target ?? target, from != to else { return }
        let translated = output?.text
        source = to
        target = from
        if let translated { text = translated }
    }

    func inspect(on surface: Surface) {
        guard case .idle = phase else { return }
        check(.inspect, on: surface)
    }

    func recheck(on surface: Surface) {
        check(.inspect, on: surface)
    }

    func download(on surface: Surface) {
        guard case .needsDownload = phase else { return }
        check(.download, on: surface)
    }

    func translate(on surface: Surface) {
        guard hasText else { phase = .idle; return }
        check(.translate, on: surface)
    }

    private func check(_ intent: Intent, on surface: Surface) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let from: String
        if let source { from = source }
        else if input.isEmpty { from = target == "en" ? "ko" : "en" }
        else if let language = NLLanguageRecognizer.dominantLanguage(for: String(input.prefix(512))) {
            from = Locale.Language(identifier: language.rawValue).minimalIdentifier
        } else {
            phase = .failed("언어를 감지하지 못했습니다. 원문 언어를 선택하세요.")
            return
        }
        let code = Locale.Language(identifier: from).languageCode
        let to = target ?? (code == .korean ? "en" : "ko")
        guard code != Locale.Language(identifier: to).languageCode else {
            phase = .failed("원문과 다른 번역 언어를 선택하세요.")
            return
        }
        phase = .checking(Request(intent: intent, surface: surface, text: input, source: from, target: to))
    }

    // Only an explicit download may prepare a session. Even a completed download
    // returns to ready and waits for a separate translation request.
    func checked(_ id: UUID, availability: Availability) {
        guard case .checking(let job) = phase, job.id == id else { return }
        switch availability {
        case .installed: phase = job.intent == .translate ? .translating(job) : .ready(job)
        case .downloadable: phase = job.intent == .download ? .downloading(job) : .needsDownload(job)
        case .unsupported: phase = .unsupported(job)
        }
    }

    func prepared(_ id: UUID, installed: Bool) {
        guard case .downloading(let job) = phase, job.id == id else { return }
        phase = installed ? .ready(job) : .needsDownload(job)
    }

    func missingPack(_ id: UUID) {
        guard let job = request, job.id == id else { return }
        phase = .needsDownload(job)
    }

    func finish(_ id: UUID, output: Output) {
        guard case .translating(let job) = phase, job.id == id else { return }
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
