import Foundation
import Observation
import Translation

/// Обёртка над Apple Translation (on-device, бесплатно, работает офлайн после загрузки языков).
/// Сессия создаётся модификатором `.translationTask` в RootView, а запросы идут через очередь.
@MainActor
@Observable
final class TranslationService {
    var configuration: TranslationSession.Configuration?
    private(set) var isReady = false

    private struct Request {
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    @ObservationIgnored private var queue: [Request] = []
    @ObservationIgnored private var waiter: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var cache: [String: String] = [:]

    func translate(_ text: String) async throws -> String {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "" }
        if let cached = cache[key] { return cached }

        if configuration == nil {
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "ru")
            )
        }

        let result = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            queue.append(Request(text: key, continuation: continuation))
            waiter?.resume()
            waiter = nil
        }
        cache[key] = result
        return result
    }

    /// Вызывается из `.translationTask`: обрабатывает очередь, пока жива сессия.
    func run(session: TranslationSession) async {
        isReady = true
        defer { isReady = false }

        while !Task.isCancelled {
            if queue.isEmpty {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { continuation in
                        self.waiter = continuation
                    }
                } onCancel: {
                    Task { @MainActor in
                        self.waiter?.resume()
                        self.waiter = nil
                    }
                }
                continue
            }

            let request = queue.removeFirst()
            do {
                let response = try await session.translate(request.text)
                request.continuation.resume(returning: response.targetText)
            } catch {
                request.continuation.resume(throwing: error)
            }
        }
    }
}
