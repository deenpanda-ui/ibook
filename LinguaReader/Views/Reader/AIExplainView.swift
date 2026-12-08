import SwiftUI
import SwiftData

struct AIRequest: Identifiable {
    enum Kind { case word, sentence }
    let id = UUID()
    let kind: Kind
    let text: String
    /// Для слова — предложение; для предложения — окружающий абзац.
    let context: String
    let lemma: String?
    let partOfSpeech: String?
    let bookTitle: String
}

/// «Объяснить» — разбор слова или предложения языковой моделью на устройстве.
struct AIExplainView: View {
    let request: AIRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AIService.self) private var ai
    @Query private var vocabulary: [VocabWord]

    @State private var output = ""
    @State private var isGenerating = false
    @State private var errorText: String?
    @State private var generationID = UUID()
    @State private var added = false

    private var answer: AIAnswer { AIAnswer(output) }

    private var alreadyInLearning: Bool {
        let key = request.kind == .word ? request.text.lowercased() : request.text
        return vocabulary.contains { $0.word == key }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    switch ai.state {
                    case .ready:
                        answerView
                    case .notDownloaded:
                        downloadCard
                    case .downloading(let fraction):
                        progressCard(title: "Скачиваю модель…", fraction: fraction)
                    case .loading:
                        progressCard(title: "Загружаю модель в память…", fraction: nil)
                    case .failed(let message):
                        failedCard(message)
                    }
                }
                .padding(20)
            }
            .background { AmbientBackground() }
            .navigationTitle("Объяснение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .task(id: ai.isReady) {
                if ai.isReady && output.isEmpty { await generate() }
            }
            .onAppear {
                if ai.wasDownloaded { ai.prepare() }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Шапка

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(request.text)
                    .font(request.kind == .word
                          ? .system(.largeTitle, design: .serif, weight: .bold)
                          : .system(.title3, design: .serif))
                    .textSelection(.enabled)
                Spacer()
                Button { Speaker.shared.speak(request.text) } label: {
                    Image(systemName: "speaker.wave.2.fill").frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
            if request.kind == .word {
                ContextText(context: request.context, word: request.text)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            Label("Разбор делает модель на вашем iPhone, без интернета", systemImage: "sparkles")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: Ответ

    private var answerView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            if output.isEmpty && isGenerating {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Модель думает…").foregroundStyle(.secondary)
                }
            }
            ForEach(answer.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    if let title = item.title {
                        Text(title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tint)
                            .textCase(.uppercase)
                    }
                    Text(item.text)
                        .font(item.title == "Перевод" ? .title3.weight(.semibold) : .body)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.thinMaterial, in: .rect(cornerRadius: 18))
            }

            if !isGenerating && !output.isEmpty {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if let translation = answer.translation {
                            Button { addToLearning(translation) } label: {
                                Label(alreadyInLearning || added ? "Уже в «Учить»" : "Учить с этим переводом",
                                      systemImage: alreadyInLearning || added ? "checkmark" : "plus")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            .disabled(alreadyInLearning || added)
                        }
                        Button {
                            Task { await generate() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Ещё раз")
                        Button {
                            UIPasteboard.general.string = request.text + "\n\n" + output
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.glass)
                        .accessibilityLabel("Копировать")
                    }
                    .controlSize(.large)
                }
            }
        }
        .animation(.smooth, value: output)
    }

    // MARK: Скачивание

    private var downloadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Умный перевод", systemImage: "sparkles")
                .font(.title3.weight(.bold))
            Text("Модель \(AIService.modelName) переводит слова по смыслу в предложении, показывает другие значения, объясняет грамматику, идиомы и фразовые глаголы.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Label("Скачивается один раз: \(AIService.sizeText)", systemImage: "arrow.down.circle")
                Label("Лучше по Wi‑Fi", systemImage: "wifi")
                Label("Потом работает без интернета", systemImage: "airplane")
                Label("Нужен iPhone 15 Pro или новее", systemImage: "iphone")
            }
            .font(.subheadline)
            Button { ai.prepare() } label: {
                Text("Скачать модель").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(18)
        .background(.thinMaterial, in: .rect(cornerRadius: 24))
    }

    private func progressCard(title: String, fraction: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            if let fraction {
                ProgressView(value: fraction)
                Text("\(Int(fraction * 100))% из \(AIService.sizeText). Можно свернуть приложение — не закрывайте его.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .padding(18)
        .background(.thinMaterial, in: .rect(cornerRadius: 24))
    }

    private func failedCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Не удалось загрузить модель", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(message).font(.footnote).foregroundStyle(.secondary)
            Button { ai.prepare() } label: {
                Text("Повторить").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
        }
        .padding(18)
        .background(.thinMaterial, in: .rect(cornerRadius: 24))
    }

    // MARK: Действия

    private func generate() async {
        let id = UUID()
        generationID = id
        output = ""
        errorText = nil
        isGenerating = true
        defer { if generationID == id { isGenerating = false } }

        let stream = request.kind == .word
            ? ai.explainWord(request.text, sentence: request.context)
            : ai.explainSentence(request.text, context: request.context)
        do {
            for try await chunk in stream {
                guard generationID == id else { return }
                output += chunk
            }
        } catch {
            guard generationID == id else { return }
            ErrorLog.record(String(describing: error), context: "Объяснение ИИ")
            errorText = "Не удалось получить ответ: \(error.localizedDescription)"
        }
    }

    private func addToLearning(_ translation: String) {
        guard !alreadyInLearning else { return }
        if request.kind == .word {
            modelContext.insert(VocabWord(word: request.text.lowercased(), translation: translation,
                                          lemma: request.lemma, partOfSpeech: request.partOfSpeech,
                                          context: request.context, contextTranslation: nil,
                                          bookTitle: request.bookTitle))
        } else {
            modelContext.insert(VocabWord(word: request.text, translation: translation, lemma: nil,
                                          partOfSpeech: nil, context: request.context,
                                          contextTranslation: nil, bookTitle: request.bookTitle,
                                          isPhrase: true))
        }
        added = true
    }
}
