import SwiftUI
import Translation

/// The SwiftUI session can present Apple's download and language identification sheets.
@available(macOS 15, *)
struct MacTranslation: View {
    let model: TextTranslation
    let request: TextTranslation.Request

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .translationTask(.init(source: request.source.map { Locale.Language(identifier: $0) },
                                   target: Locale.Language(identifier: request.target))) { session in
                guard model.request?.id == request.id, !Task.isCancelled else { return }
                do {
                    let result = try await session.translate(request.text)
                    model.finish(request.id, output: .init(text: result.targetText,
                        source: result.sourceLanguage.minimalIdentifier, target: result.targetLanguage.minimalIdentifier))
                } catch is CancellationError {
                    model.fail(request.id, message: "번역을 취소했습니다. 다시 시도할 수 있습니다.")
                } catch TranslationError.unableToIdentifyLanguage {
                    model.fail(request.id, message: "언어를 감지하지 못했습니다. 원문 언어를 선택하세요.")
                } catch TranslationError.unsupportedLanguagePairing, TranslationError.unsupportedSourceLanguage,
                        TranslationError.unsupportedTargetLanguage {
                    model.fail(request.id, message: "이 언어 조합은 지원되지 않습니다. 다른 언어를 선택하세요.")
                } catch {
                    model.fail(request.id, message: "번역하지 못했습니다. 언어 다운로드와 연결 상태를 확인한 뒤 다시 시도하세요.")
                }
            }
    }

    static func languages() async -> [String] {
        await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    }
}
