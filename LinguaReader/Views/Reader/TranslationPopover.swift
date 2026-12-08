import SwiftUI
import SwiftData
import UIKit

/// Что показывать в «пузыре» перевода.
struct LookupCard: Identifiable, Equatable {
    enum Kind: Equatable { case word, sentence }

    let id = UUID()
    let kind: Kind
    /// Слово (без знаков препинания) или предложение/выделенный фрагмент.
    let text: String
    /// Для слова — предложение, в котором оно встретилось; для предложения — весь абзац.
    let context: String
    let wordRangeInContext: NSRange?
    var lemma: String?
    var partOfSpeech: String?
    /// Где на экране слово/предложение (координаты окна).
    let anchor: CGRect
}

/// Форма «пузыря» со стрелкой к слову.
struct CalloutShape: Shape {
    var arrowX: CGFloat
    var arrowOnTop: Bool
    var cornerRadius: CGFloat = 24
    static let arrowSize = CGSize(width: 22, height: 10)

    func path(in rect: CGRect) -> Path {
        let size = Self.arrowSize
        let body = CGRect(x: rect.minX,
                          y: arrowOnTop ? rect.minY + size.height : rect.minY,
                          width: rect.width,
                          height: rect.height - size.height)
        var path = Path(roundedRect: body, cornerRadius: cornerRadius, style: .continuous)
        let x = min(max(arrowX, cornerRadius + size.width / 2), rect.width - cornerRadius - size.width / 2)
        var arrow = Path()
        if arrowOnTop {
            arrow.move(to: CGPoint(x: x - size.width / 2, y: body.minY + 1))
            arrow.addQuadCurve(to: CGPoint(x: x, y: rect.minY), control: CGPoint(x: x - 3, y: rect.minY + 2))
            arrow.addQuadCurve(to: CGPoint(x: x + size.width / 2, y: body.minY + 1), control: CGPoint(x: x + 3, y: rect.minY + 2))
        } else {
            arrow.move(to: CGPoint(x: x - size.width / 2, y: body.maxY - 1))
            arrow.addQuadCurve(to: CGPoint(x: x, y: rect.maxY), control: CGPoint(x: x - 3, y: rect.maxY - 2))
            arrow.addQuadCurve(to: CGPoint(x: x + size.width / 2, y: body.maxY - 1), control: CGPoint(x: x + 3, y: rect.maxY - 2))
        }
        arrow.closeSubpath()
        path.addPath(arrow)
        return path
    }
}

/// «Пузырь» перевода над текстом.
struct TranslationPopover: View {
    let card: LookupCard
    let tint: Color
    let arrowOnTop: Bool
    let arrowX: CGFloat
    let isInLearning: Bool
    let isFavorite: Bool
    var examples: (String) -> [String]
    var onAddToLearning: (_ translation: String, _ contextTranslation: String?) -> Void
    var onToggleFavorite: (_ translation: String) -> Void
    var onExplain: () -> Void
    var onBreakdown: (_ translation: String?) -> Void
    var onAI: () -> Void
    /// Сколько места по высоте можно занять тексту перевода (чтобы не закрыть предложение).
    var maxTextHeight: CGFloat = 180

    @Environment(TranslationService.self) private var translator
    @AppStorage(ReaderPrefs.translationScale) private var scale = ReaderPrefs.Defaults.translationScale
    @State private var translation: String?
    @State private var lemmaTranslation: String?
    @State private var errorText: String?
    @State private var showExamples = false
    @State private var exampleList: [String] = []
    @State private var copied = false

    private let foreground = Color.white

    var body: some View {
        content
            .foregroundStyle(foreground)
            .tint(.white)
            .padding(.horizontal, 18)
            .padding(.top, 14 + (arrowOnTop ? CalloutShape.arrowSize.height : 0))
            .padding(.bottom, 14 + (arrowOnTop ? 0 : CalloutShape.arrowSize.height))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CalloutShape(arrowX: arrowX, arrowOnTop: arrowOnTop).fill(tint))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
            .task(id: card.id) { await load() }
            .sensoryFeedback(.success, trigger: copied)
    }

    @ViewBuilder
    private var content: some View {
        if card.kind == .word { wordContent } else { sentenceContent }
    }

    // MARK: Слово

    private var wordContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.text)
                        .font(.system(size: 21 * scale, weight: .bold))
                    translationText(font: .system(size: 20 * scale, weight: .medium))
                }
                Spacer(minLength: 6)
                actionCapsule(learnFirst: false)
            }

            if card.lemma != nil || card.partOfSpeech != nil {
                Rectangle().fill(.white.opacity(0.3)).frame(height: 0.5)
                lexicalLine
            }

            HStack(spacing: 8) {
                chip("Объяснить", systemImage: "sparkles", action: onAI)
                chip("Примеры", systemImage: showExamples ? "chevron.down" : "chevron.right", trailingIcon: true) {
                    if exampleList.isEmpty { exampleList = examples(card.text) }
                    withAnimation(.snappy) { showExamples.toggle() }
                }
                Spacer(minLength: 0)
                Button(action: onExplain) {
                    Image(systemName: "character.book.closed").font(.footnote)
                }
                .accessibilityLabel("Толковый словарь")
                Button {
                    UIPasteboard.general.string = [card.text, translation].compactMap { $0 }.joined(separator: " — ")
                    copied.toggle()
                } label: {
                    Image(systemName: "doc.on.doc").font(.footnote)
                }
                .accessibilityLabel("Копировать")
            }

            if showExamples {
                examplesView
            }
        }
    }

    private var lexicalLine: some View {
        let base = card.lemma ?? card.text.lowercased()
        let pos = card.partOfSpeech.map { " · \($0)" } ?? ""
        let meaning = (card.lemma != nil && card.lemma != card.text.lowercased()) ? lemmaTranslation : translation
        return Text("\(Text(base).bold())\(Text(pos).foregroundStyle(.white.opacity(0.72)))\(meaning.map { " — \($0)" } ?? "")")
            .font(.system(size: 15 * scale))
    }

    private var examplesView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if exampleList.isEmpty {
                Text("В этой книге других примеров нет.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.75))
            } else {
                CappedScrollView(maxHeight: 160) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(exampleList, id: \.self) { sentence in
                            ContextText(context: sentence, word: card.text,
                                        font: .system(.footnote, design: .serif), highlightColor: .white)
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(.white.opacity(0.12), in: .rect(cornerRadius: 14))
        .transition(.opacity)
    }

    // MARK: Предложение

    private var sentenceContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            CappedScrollView(maxHeight: maxTextHeight) {
                translationText(font: .system(size: 17 * scale, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                chip("Объяснить", systemImage: "sparkles", action: onAI)
                Spacer(minLength: 0)
                chip("Разобрать", systemImage: "square.grid.2x2") { onBreakdown(translation) }
                actionCapsule(learnFirst: true)
            }
        }
    }

    // MARK: Общие элементы

    @ViewBuilder
    private func translationText(font: Font) -> some View {
        if let translation {
            Text(translation)
                .font(font)
                .textSelection(.enabled)
                .transition(.opacity)
        } else if let errorText {
            Text(errorText)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
        } else {
            HStack(spacing: 8) {
                ProgressView().tint(.white)
                Text("Перевожу…").foregroundStyle(.white.opacity(0.8))
            }
            .font(.subheadline)
        }
    }

    /// Капсула кнопок: озвучить · избранное · учить.
    private func actionCapsule(learnFirst: Bool) -> some View {
        HStack(spacing: 0) {
            if learnFirst { learnButton; separator }
            iconButton("speaker.wave.2.fill", label: "Озвучить") { Speaker.shared.speak(card.text) }
            separator
            iconButton(isFavorite ? "star.fill" : "star", label: "Избранное") {
                if let translation { onToggleFavorite(translation) }
            }
            .disabled(translation == nil)
            if !learnFirst { separator; learnButton }
        }
        .padding(.horizontal, 4)
        .background(.white.opacity(0.16), in: .capsule)
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
    }

    private var learnButton: some View {
        iconButton(isInLearning ? "checkmark" : "plus", label: isInLearning ? "Уже в «Учить»" : "Учить") {
            if let translation { onAddToLearning(translation, nil) }
        }
        .disabled(isInLearning || translation == nil)
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.3)).frame(width: 0.5, height: 20)
    }

    private func iconButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func chip(_ title: String, systemImage: String, trailingIcon: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if !trailingIcon { Image(systemName: systemImage) }
                Text(title)
                if trailingIcon { Image(systemName: systemImage).font(.caption.weight(.bold)) }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.white.opacity(0.16), in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: Загрузка

    private func load() async {
        translation = nil
        lemmaTranslation = nil
        errorText = nil
        showExamples = false
        exampleList = []
        do {
            let result = try await translator.translate(card.text)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { translation = result }
            if card.kind == .word, let lemma = card.lemma, lemma != card.text.lowercased() {
                let lemmaResult = try? await translator.translate(lemma)
                guard !Task.isCancelled else { return }
                lemmaTranslation = lemmaResult
            }
        } catch {
            guard !Task.isCancelled else { return }
            ErrorLog.record(String(describing: error), context: "Перевод")
            errorText = "Перевод недоступен. Разрешите загрузку английского и русского языков для перевода на устройстве."
        }
    }
}

// MARK: - Разбор предложения

struct BreakdownRequest: Identifiable {
    let id = UUID()
    let sentence: String
    let translation: String?
    let bookTitle: String
}

/// «Разобрать»: перевод каждого слова предложения с возможностью добавить в «Учить».
struct SentenceBreakdownView: View {
    let request: BreakdownRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(TranslationService.self) private var translator
    @Query private var vocabulary: [VocabWord]

    @State private var tokens: [TextTools.Token] = []
    @State private var translations: [String: String] = [:]
    @State private var sentenceTranslation: String?

    private var learned: Set<String> { Set(vocabulary.filter { !$0.isPhrase }.map(\.word)) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            Text(request.sentence)
                                .font(.system(.title3, design: .serif))
                            Spacer()
                            Button { Speaker.shared.speak(request.sentence) } label: {
                                Image(systemName: "speaker.wave.2.fill").frame(width: 22, height: 22)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                        }
                        if let sentenceTranslation {
                            Text(sentenceTranslation).foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("Слова") {
                    ForEach(tokens) { token in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(token.word).font(.system(.headline, design: .serif))
                                    if let lemma = token.lemma, lemma != token.word.lowercased() {
                                        Text("(\(lemma))").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                if let pos = token.partOfSpeech {
                                    Text(pos).font(.caption2).foregroundStyle(.tertiary)
                                }
                                Text(translations[token.id] ?? "…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { Speaker.shared.speak(token.word) } label: {
                                Image(systemName: "speaker.wave.2")
                            }
                            .buttonStyle(.borderless)
                            Button { add(token) } label: {
                                Image(systemName: learned.contains(token.id) ? "checkmark.circle.fill" : "plus.circle.fill")
                                    .font(.title3)
                            }
                            .buttonStyle(.borderless)
                            .disabled(learned.contains(token.id) || translations[token.id] == nil)
                        }
                    }
                }
            }
            .navigationTitle("Разбор предложения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
    }

    private func load() async {
        tokens = TextTools.tokens(in: request.sentence)
        sentenceTranslation = request.translation
        if sentenceTranslation == nil {
            sentenceTranslation = try? await translator.translate(request.sentence)
        }
        for token in tokens {
            if Task.isCancelled { return }
            if let result = try? await translator.translate(token.word) {
                translations[token.id] = result
            }
        }
    }

    private func add(_ token: TextTools.Token) {
        guard let translation = translations[token.id], !learned.contains(token.id) else { return }
        modelContext.insert(VocabWord(word: token.id, translation: translation, lemma: token.lemma,
                                      partOfSpeech: token.partOfSpeech, context: request.sentence,
                                      contextTranslation: sentenceTranslation, bookTitle: request.bookTitle))
    }
}
