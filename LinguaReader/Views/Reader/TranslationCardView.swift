import SwiftUI
import UIKit

/// Что показывать в «сноске» перевода.
struct LookupCard: Identifiable, Equatable {
    enum Kind: Equatable { case word, sentence }

    let id = UUID()
    let kind: Kind
    /// Слово (без знаков препинания) или выделенный фрагмент.
    let text: String
    /// Предложение, в котором встретилось слово.
    let context: String
    let wordRangeInContext: NSRange?
    var lemma: String?
    var partOfSpeech: String?
}

/// Стеклянная карточка-сноска с переводом слова или предложения.
struct TranslationCardView: View {
    let card: LookupCard
    let tint: Color
    let isInVocabulary: Bool
    let isFavorite: Bool
    var onClose: () -> Void
    var onAddToVocabulary: (_ translation: String, _ contextTranslation: String?) -> Void
    var onToggleFavorite: (_ translation: String) -> Void
    var onOpenDictionary: () -> Void

    @Environment(TranslationService.self) private var translator
    @State private var translation: String?
    @State private var lemmaTranslation: String?
    @State private var contextTranslation: String?
    @State private var isTranslatingContext = false
    @State private var errorText: String?
    @State private var dragOffset: CGFloat = 0
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            translationBlock
            if card.kind == .word { contextBlock }
            actions
        }
        .padding(20)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(.regular.tint(tint.opacity(0.55)), in: .rect(cornerRadius: 32))
        .shadow(color: .black.opacity(0.12), radius: 24, y: 8)
        .offset(y: max(0, dragOffset))
        .gesture(
            DragGesture()
                .onChanged { dragOffset = $0.translation.height }
                .onEnded { value in
                    if value.translation.height > 90 { onClose() }
                    withAnimation(.spring) { dragOffset = 0 }
                }
        )
        .task(id: card.id) { await load() }
        .sensoryFeedback(.success, trigger: copied)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                if card.kind == .word {
                    Text(card.text)
                        .font(.system(.title, design: .serif, weight: .semibold))
                        .textSelection(.enabled)
                    HStack(spacing: 6) {
                        if let pos = card.partOfSpeech { GlassTag(text: pos, tint: .accentColor) }
                        if let lemma = card.lemma, lemma != card.text.lowercased() {
                            GlassTag(text: "форма: \(lemma)", systemImage: "arrow.turn.down.right")
                        }
                    }
                } else {
                    Label("Перевод фрагмента", systemImage: "text.quote")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    CappedScrollView(maxHeight: 90) {
                        Text(card.text)
                            .font(.system(.callout, design: .serif))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        Speaker.shared.speak(card.text)
                    } label: {
                        Image(systemName: "speaker.wave.2.fill").frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Озвучить")
                    Button(action: onClose) {
                        Image(systemName: "xmark").frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Закрыть")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
        }
    }

    // MARK: Translation

    private var translationBlock: some View {
        Group {
            if let translation {
                VStack(alignment: .leading, spacing: 6) {
                    CappedScrollView(maxHeight: card.kind == .word ? 90 : 200) {
                        Text(translation)
                            .font(card.kind == .word ? .title2.weight(.medium) : .body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let lemma = card.lemma, let lemmaTranslation, lemma != card.text.lowercased() {
                        Text("**\(lemma)** — \(lemmaTranslation)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Перевожу…").foregroundStyle(.secondary)
                }
            }
        }
        .animation(.smooth, value: translation)
    }

    private var contextBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            ContextText(context: card.context, highlight: card.wordRangeInContext)
                .foregroundStyle(.secondary)
                .lineLimit(5)
            if let contextTranslation {
                Text(contextTranslation)
                    .font(.callout)
                    .transition(.opacity)
            } else {
                Button {
                    Task { await translateContext() }
                } label: {
                    Label(isTranslatingContext ? "Перевожу…" : "Перевести предложение", systemImage: "text.bubble")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(isTranslatingContext)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 18))
    }

    // MARK: Actions

    private var actions: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if card.kind == .word {
                    Button {
                        if let translation { onAddToVocabulary(translation, contextTranslation) }
                    } label: {
                        Label(isInVocabulary ? "В словаре" : "Учить",
                              systemImage: isInVocabulary ? "checkmark" : "graduationcap.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isInVocabulary || translation == nil)
                }

                Button {
                    if let translation { onToggleFavorite(translation) }
                } label: {
                    Label("Избранное", systemImage: isFavorite ? "star.fill" : "star")
                        .frame(maxWidth: .infinity)
                }
                .modifier(FavoriteButtonStyle(prominent: card.kind == .sentence))
                .disabled(translation == nil)

                if card.kind == .word {
                    Button(action: onOpenDictionary) {
                        Image(systemName: "character.book.closed")
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Толковый словарь")
                }

                Button {
                    UIPasteboard.general.string = [card.text, translation].compactMap { $0 }.joined(separator: " — ")
                    copied.toggle()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Копировать")
            }
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .controlSize(.large)
        }
    }

    // MARK: Loading

    private func load() async {
        translation = nil
        lemmaTranslation = nil
        contextTranslation = nil
        errorText = nil
        do {
            let result = try await translator.translate(card.text)
            guard !Task.isCancelled else { return }
            withAnimation { translation = result }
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

    private func translateContext() async {
        isTranslatingContext = true
        defer { isTranslatingContext = false }
        if let result = try? await translator.translate(card.context) {
            withAnimation { contextTranslation = result }
        }
    }
}

private struct FavoriteButtonStyle: ViewModifier {
    let prominent: Bool
    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.glass)
        }
    }
}
