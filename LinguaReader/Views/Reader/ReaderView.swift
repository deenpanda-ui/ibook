import SwiftUI
import SwiftData

/// Режим чтения.
struct ReaderView: View {
    @Bindable var book: Book

    @Environment(\.modelContext) private var modelContext
    @Query private var vocabulary: [VocabWord]
    @Query private var favorites: [FavoriteItem]

    @AppStorage(ReaderPrefs.fontSize) private var fontSize: Double = 19
    @AppStorage(ReaderPrefs.font) private var fontRaw: String = ReaderFont.newYork.rawValue
    @AppStorage(ReaderPrefs.lineSpacing) private var lineSpacing: Double = 1.45
    @AppStorage(ReaderPrefs.theme) private var themeRaw: String = ReaderTheme.paper.rawValue

    @State private var content: BookContent?
    @State private var loadFailed = false
    @State private var card: LookupCard?
    @State private var showSettings = false
    @State private var showChapters = false
    @State private var toast: Toast?
    @State private var dictionaryTerm: DictionaryTerm?

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .paper }

    private var style: ReaderStyle {
        ReaderStyle(fontSize: fontSize,
                    font: ReaderFont(rawValue: fontRaw) ?? .newYork,
                    lineSpacing: lineSpacing,
                    theme: theme)
    }

    private var vocabularySet: Set<String> { Set(vocabulary.map(\.word)) }

    private var chapterIndex: Int {
        guard let content, !content.chapters.isEmpty else { return 0 }
        return min(max(book.currentChapter, 0), content.chapters.count - 1)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(uiColor: theme.background).ignoresSafeArea()

            if let content, content.chapters.indices.contains(chapterIndex) {
                ReaderTextView(
                    chapter: content.chapters[chapterIndex],
                    style: style,
                    vocabulary: vocabularySet,
                    initialProgress: book.chapterProgress,
                    isCardVisible: card != nil,
                    onWordTap: showWord,
                    onSelection: showSelection,
                    onTapEmpty: { withAnimation(.spring(duration: 0.35)) { card = nil } },
                    onProgress: { book.chapterProgress = $0 }
                )
                .ignoresSafeArea(edges: .bottom)
            } else if loadFailed {
                ContentUnavailableView("Не удалось открыть книгу", systemImage: "book.closed",
                                       description: Text("Попробуйте импортировать файл заново."))
            } else {
                ProgressView()
            }

            bottomOverlay
        }
        .overlay(alignment: .top) {
            if let toast {
                ToastView(toast: toast).padding(.top, 8)
            }
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showChapters = true } label: { Image(systemName: "list.bullet") }
                    .accessibilityLabel("Оглавление")
                Button { showSettings = true } label: { Image(systemName: "textformat.size") }
                    .accessibilityLabel("Настройки текста")
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .sheet(isPresented: $showSettings) {
            ReaderSettingsView()
        }
        .sheet(isPresented: $showChapters) {
            ChaptersView(titles: content?.chapters.map(\.title) ?? book.chapterTitles,
                         current: chapterIndex,
                         onSelect: goToChapter)
        }
        .sheet(item: $dictionaryTerm) { term in
            DictionaryView(term: term.term).ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: toast?.id)
        .task { await load() }
    }

    // MARK: Bottom overlay

    @ViewBuilder
    private var bottomOverlay: some View {
        Group {
            if let card {
                TranslationCardView(
                    card: card,
                    tint: Color(uiColor: theme.background),
                    isInVocabulary: vocabularySet.contains(card.text.lowercased()),
                    isFavorite: isFavorite(card),
                    onClose: { withAnimation(.spring(duration: 0.35)) { self.card = nil } },
                    onAddToVocabulary: { addToVocabulary(card, translation: $0, contextTranslation: $1) },
                    onToggleFavorite: { toggleFavorite(card, translation: $0) },
                    onOpenDictionary: { dictionaryTerm = DictionaryTerm(term: card.lemma ?? card.text) }
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let content {
                bottomBar(content: content)
                    .transition(.opacity)
            }
        }
        .animation(.spring(duration: 0.35), value: card?.id)
    }

    private func bottomBar(content: BookContent) -> some View {
        let count = content.chapters.count
        return GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button { goToChapter(chapterIndex - 1) } label: {
                    Image(systemName: "chevron.left").frame(width: 22, height: 22)
                }
                .buttonBorderShape(.circle)
                .disabled(chapterIndex == 0)
                .accessibilityLabel("Предыдущая глава")

                Button { showChapters = true } label: {
                    VStack(spacing: 2) {
                        Text(content.chapters[chapterIndex].title)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        Text("Глава \(chapterIndex + 1) из \(count) · \(Int(book.progress * 100))%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }

                Button { goToChapter(chapterIndex + 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 22, height: 22)
                }
                .buttonBorderShape(.circle)
                .disabled(chapterIndex >= count - 1)
                .accessibilityLabel("Следующая глава")
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
    }

    // MARK: Actions

    private func load() async {
        book.lastOpenedAt = .now
        guard content == nil else { return }
        let data = book.contentData
        let decoded = await Task.detached(priority: .userInitiated) {
            try? JSONDecoder().decode(BookContent.self, from: data)
        }.value
        if let decoded {
            content = decoded
        } else {
            loadFailed = true
            ErrorLog.record("Не удалось прочитать содержимое книги «\(book.title)»", context: "Чтение")
        }
    }

    private func goToChapter(_ index: Int) {
        guard let content, content.chapters.indices.contains(index) else { return }
        card = nil
        book.chapterProgress = 0
        book.currentChapter = index
    }

    private func showWord(_ info: WordTapInfo) {
        let cleaned = TextTools.cleanWord(info.word)
        guard !cleaned.isEmpty else { return }
        let sentence = TextTools.sentence(around: info.range, in: info.paragraph)
        let lexical = sentence.wordRange.location == NSNotFound
            ? TextTools.LexicalInfo()
            : TextTools.lexicalInfo(for: sentence.wordRange, in: sentence.text)
        withAnimation(.spring(duration: 0.35)) {
            card = LookupCard(kind: .word, text: cleaned, context: sentence.text,
                              wordRangeInContext: sentence.wordRange.location == NSNotFound ? nil : sentence.wordRange,
                              lemma: lexical.lemma, partOfSpeech: lexical.partOfSpeech)
        }
    }

    private func showSelection(_ info: SelectionInfo) {
        withAnimation(.spring(duration: 0.35)) {
            card = LookupCard(kind: .sentence, text: info.text, context: info.text, wordRangeInContext: nil)
        }
    }

    private func addToVocabulary(_ card: LookupCard, translation: String, contextTranslation: String?) {
        let key = card.text.lowercased()
        guard !vocabulary.contains(where: { $0.word == key }) else { return }
        modelContext.insert(VocabWord(word: key, translation: translation, lemma: card.lemma,
                                      partOfSpeech: card.partOfSpeech, context: card.context,
                                      contextTranslation: contextTranslation, bookTitle: book.title))
        showToast("Добавлено в «Учить слова»", systemImage: "graduationcap.fill")
    }

    private func favoriteKind(_ card: LookupCard) -> FavoriteKind {
        card.kind == .word ? .word : .sentence
    }

    private func isFavorite(_ card: LookupCard) -> Bool {
        let kind = favoriteKind(card).rawValue
        return favorites.contains { $0.kindRaw == kind && $0.text.caseInsensitiveCompare(card.text) == .orderedSame }
    }

    private func toggleFavorite(_ card: LookupCard, translation: String) {
        let kind = favoriteKind(card)
        if let existing = favorites.first(where: {
            $0.kindRaw == kind.rawValue && $0.text.caseInsensitiveCompare(card.text) == .orderedSame
        }) {
            modelContext.delete(existing)
            showToast("Удалено из избранного", systemImage: "star.slash")
        } else {
            modelContext.insert(FavoriteItem(kind: kind, text: card.text, translation: translation,
                                             context: card.kind == .word ? card.context : "",
                                             bookTitle: book.title))
            showToast("Добавлено в избранное", systemImage: "star.fill")
        }
    }

    private func showToast(_ text: String, systemImage: String) {
        let newToast = Toast(text: text, systemImage: systemImage)
        withAnimation(.spring) { toast = newToast }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.spring) {
                if toast?.id == newToast.id { toast = nil }
            }
        }
    }
}
