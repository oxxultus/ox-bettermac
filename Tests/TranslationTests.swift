import Foundation

@main
struct TranslationTests {
    @MainActor
    static func main() {
        let model = TextTranslation()
        model.inspect(on: .sidebar)
        let probe = model.request!
        precondition(probe.intent == .inspect && probe.source == "en" && probe.target == "ko")
        model.checked(probe.id, availability: .downloadable)
        guard case .needsDownload = model.phase else { fatalError("Never automatically download") }
        model.download(on: .sidebar)
        let install = model.request!
        model.checked(install.id, availability: .downloadable)
        precondition(model.downloading && !model.translating)
        model.cancel(on: .sidebar)
        model.prepared(install.id, installed: true)
        guard case .needsDownload = model.phase else { fatalError("Ignored cancellation") }
        model.download(on: .notch)
        let next = model.request!
        model.checked(next.id, availability: .downloadable)
        model.prepared(next.id, installed: true)
        guard case .ready = model.phase else { fatalError("Install must not translate") }
        model.text = "Hello"
        model.translate(on: .sidebar)
        let service = model.request!
        model.checked(service.id, availability: .downloadable)
        guard case .needsDownload = model.phase else { fatalError("Service cannot trigger download") }
        model.recheck(on: .sidebar)
        model.checked(model.request!.id, availability: .unsupported)
        guard case .unsupported = model.phase else { fatalError("Unsupported pair") }
        model.text = " \n "
        model.translate(on: .sidebar)
        precondition(!model.hasText && model.request == nil)
        model.text = "  내일 아침에 회의가 있습니다.  "
        model.translate(on: .sidebar)
        let first = model.request!
        precondition(first.source == "ko" && first.target == "en" && first.text == "내일 아침에 회의가 있습니다.")
        model.cancel(on: .notch)
        precondition(model.request?.id == first.id)
        model.text = "The meeting starts at nine."
        precondition(model.request == nil)
        model.translate(on: .notch)
        let second = model.request!
        precondition(second.target == "ko" && second.surface == .notch)
        model.checked(second.id, availability: .installed)
        let sample = TextTranslation.Output(text: "회의는 아홉 시에 시작됩니다.", source: "en", target: "ko")
        model.fail(first.id, message: "stale")
        model.finish(first.id, output: sample)
        precondition(model.request?.id == second.id && model.output == nil)
        model.finish(second.id, output: sample)
        precondition(model.output?.text == sample.text)
        model.swap()
        precondition(model.text == sample.text && model.source == "ko" && model.target == "en" && model.output == nil)
        model.translate(on: .notch)
        let cancelled = model.request!
        model.cancel(on: .notch)
        model.finish(cancelled.id, output: sample)
        precondition(model.output == nil && model.request == nil)
        model.target = "ko"
        model.translate(on: .sidebar)
        guard case .failed = model.phase else { fatalError("Identical languages must fail before requesting a session") }
        model.target = "ja"
        model.translate(on: .sidebar)
        let attempt = model.request!
        model.fail(attempt.id, message: "offline")
        model.translate(on: .sidebar)
        let retry = model.request!
        precondition(retry.id != attempt.id && retry.target == "ja")
        model.checked(retry.id, availability: .installed)
        model.finish(retry.id, output: .init(text: " ", source: "ko", target: "ja"))
        guard case .failed = model.phase else { fatalError("Empty output must not be a success") }
        model.translate(on: .notch)
        model.source = "en"
        precondition(model.request == nil && model.output == nil)
        model.target = "en-GB"
        model.translate(on: .sidebar)
        precondition(model.request == nil)
        model.source = nil
        model.target = nil
        model.translate(on: .sidebar)
        let last = model.request!
        model.clear()
        model.finish(last.id, output: sample)
        precondition(model.text.isEmpty && model.output == nil && model.request == nil)
        model.setLanguages([])
        precondition(!model.loadedLanguages)
        model.setLanguages(["fr", "en", "ja", "ko", "en"])
        precondition(model.languages == ["ko", "en", "ja", "fr"])
        print("Translation routing, cancellation, invalidation, language list, errors and retry passed")
    }
}
