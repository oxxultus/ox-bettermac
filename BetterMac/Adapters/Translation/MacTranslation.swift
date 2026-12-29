import SwiftUI
import Translation

@available(macOS 15, *)
struct MacTranslation: View {
    let model: TextTranslation
    let request: TextTranslation.Request
    private var source: Locale.Language { .init(identifier: request.source) }
    private var target: Locale.Language { .init(identifier: request.target) }

    @ViewBuilder var body: some View {
        if model.downloading {
            // Only the visible, user-initiated download action may ask macOS for a pack.
            Color.clear.translationTask(.init(source: source, target: target)) { session in
                guard active, model.downloading else { return }
                do {
                    try await session.prepareTranslation()
                    let installed = await LanguageAvailability().status(from: source, to: target) == .installed
                    if active { model.prepared(request.id, installed: installed) }
                } catch is CancellationError {
                    model.missingPack(request.id)
                } catch {
                    model.fail(request.id, message: "언어 다운로드가 완료되지 않았습니다. 연결과 저장 공간을 확인하고 다시 확인하세요.")
                }
            }
        } else if model.translating {
            if #available(macOS 26, *) {
                Color.clear.task {
                    guard active else { return }
                    await translate(TranslationSession(installedSource: source, target: target))
                }
            } else {
                Color.clear.translationTask(.init(source: source, target: target)) { session in
                    await translate(session)
                }
            }
        } else {
            Color.clear.task {
                guard active else { return }
                let status = await LanguageAvailability().status(from: source, to: target)
                guard active else { return }
                switch status {
                case .installed: model.checked(request.id, availability: .installed)
                case .supported: model.checked(request.id, availability: .downloadable)
                case .unsupported: model.checked(request.id, availability: .unsupported)
                @unknown default: model.fail(request.id, message: "언어 설치 상태를 다시 확인하세요.")
                }
            }
        }
    }

    private var active: Bool { model.request?.id == request.id && !Task.isCancelled }

    private func translate(_ session: TranslationSession) async {
        guard active, model.translating else { return }
        guard await LanguageAvailability().status(from: source, to: target) == .installed else {
            model.missingPack(request.id)
            return
        }
        guard active else { return }
        do {
            let result = try await session.translate(request.text)
            model.finish(request.id, output: .init(text: result.targetText,
                source: result.sourceLanguage.minimalIdentifier, target: result.targetLanguage.minimalIdentifier))
        } catch is CancellationError {
            if active { model.cancel(on: request.surface) }
        } catch {
            guard active else { return }
            if await LanguageAvailability().status(from: source, to: target) == .supported {
                model.missingPack(request.id)
            } else {
                model.fail(request.id, message: "번역하지 못했습니다. 원문 언어를 확인한 뒤 다시 시도하세요.")
            }
        }
    }

    static func languages() async -> [String] {
        await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    }
}
