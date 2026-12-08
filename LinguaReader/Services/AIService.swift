import Foundation
import Observation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

/// Языковая модель на устройстве (MLX): перевод по контексту, значения, грамматика, идиомы.
/// Модель скачивается один раз (~1,3 ГБ) и дальше работает без интернета.
@MainActor
@Observable
final class AIService {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    static let configuration = LLMRegistry.qwen3_5_2b_4bit
    static let modelName = "Qwen 3.5 · 2B"
    static let sizeText = "≈ 1,3 ГБ"
    private static let downloadedKey = "ai.modelDownloaded"

    private(set) var state: State

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init() {
        state = .notDownloaded
    }

    var wasDownloaded: Bool { UserDefaults.standard.bool(forKey: Self.downloadedKey) }

    var isReady: Bool { state == .ready }

    /// Скачивает (если нужно) и загружает модель в память.
    func prepare() {
        if container != nil { state = .ready; return }
        if loadTask != nil { return }
        state = wasDownloaded ? .loading : .downloading(0)
        loadTask = Task { [weak self] in
            await self?.load()
            self?.loadTask = nil
        }
    }

    private func load() async {
        do {
            let loaded = try await LLMModelFactory.shared.loadContainer(
                from: #hubDownloader(),
                using: #huggingFaceTokenizerLoader(),
                configuration: Self.configuration,
                progressHandler: { progress in
                let fraction = progress.fractionCompleted
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if fraction < 0.999 {
                        self.state = .downloading(fraction)
                    } else {
                        self.state = .loading
                    }
                }
            })
            container = loaded
            UserDefaults.standard.set(true, forKey: Self.downloadedKey)
            state = .ready
        } catch {
            ErrorLog.record(String(describing: error), context: "Модель ИИ")
            state = .failed(error.localizedDescription)
        }
    }

    /// Выгружает модель из памяти (файлы остаются на устройстве).
    func unload() {
        container = nil
        if state == .ready { state = .notDownloaded }
    }

    // MARK: - Запросы

    private static let instructions = """
    Ты — опытный преподаватель английского языка для русскоязычного ученика, который читает книгу в оригинале. \
    Отвечай по-русски, кратко и точно. Не добавляй вступлений и заключений. Строго соблюдай формат ответа.
    """

    func explainWord(_ word: String, sentence: String) -> AsyncThrowingStream<String, Error> {
        let prompt = """
        Слово: «\(word)»
        Предложение из книги: «\(sentence)»

        Ответь строго в формате (каждый пункт с новой строки):
        ПЕРЕВОД: перевод слова именно в этом предложении (1–3 слова)
        ФОРМА: начальная форма и часть речи
        ЗНАЧЕНИЯ: 2–4 других частых значения через запятую
        ПОЯСНЕНИЕ: 1–2 предложения, почему здесь такое значение; если слово — часть фразового глагола или устойчивого выражения, назови его и переведи
        ПРИМЕР: короткий пример на английском — перевод
        """
        return stream(prompt, maxTokens: 320)
    }

    func explainSentence(_ sentence: String, context: String) -> AsyncThrowingStream<String, Error> {
        let contextLine = context != sentence ? "Окружающий текст: «\(context.prefix(600))»\n" : ""
        let prompt = """
        Предложение из книги: «\(sentence)»
        \(contextLine)
        Ответь строго в формате (каждый пункт с новой строки):
        ПЕРЕВОД: естественный литературный перевод с учётом контекста
        ДОСЛОВНО: дословный перевод
        ГРАММАТИКА: 1–3 коротких пункта о грамматике (время глагола, конструкции)
        ВЫРАЖЕНИЯ: фразовые глаголы и устойчивые выражения из предложения с переводом (или «нет»)
        """
        return stream(prompt, maxTokens: 500)
    }

    private func stream(_ prompt: String, maxTokens: Int) -> AsyncThrowingStream<String, Error> {
        guard let container else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.notReady) }
        }
        let session = ChatSession(
            container,
            instructions: Self.instructions,
            generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0.3),
            additionalContext: ["enable_thinking": false]
        )
        return session.streamResponse(to: prompt, role: .user, images: [], videos: [], audios: [])
    }

    enum AIError: LocalizedError {
        case notReady
        var errorDescription: String? { "Модель ещё не загружена." }
    }
}

/// Разбор ответа модели вида «КЛЮЧ: значение».
struct AIAnswer {
    struct Item: Identifiable {
        let id = UUID()
        let title: String?
        let text: String
    }

    let items: [Item]

    init(_ raw: String) {
        let cleaned = raw
            .replacingOccurrences(of: "<think>", with: "")
            .replacingOccurrences(of: "</think>", with: "")
            .replacingOccurrences(of: "**", with: "")
        var result: [Item] = []
        for line in cleaned.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if let colon = trimmed.firstIndex(of: ":") {
                let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty, key.count <= 14, key == key.uppercased(), key.rangeOfCharacter(from: .letters) != nil {
                    let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    result.append(Item(title: key.capitalized, text: value))
                    continue
                }
            }
            if let last = result.last {
                result[result.count - 1] = Item(title: last.title, text: last.text + "\n" + trimmed)
            } else {
                result.append(Item(title: nil, text: trimmed))
            }
        }
        items = result
    }

    /// Перевод из ответа (строка «ПЕРЕВОД:»).
    var translation: String? {
        items.first { $0.title == "Перевод" }?.text
    }
}
