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
    @AppStorage("reader.gestureHintSeen") private var gestureHintSeen = false

    @State private var content: BookContent?
    @State private var loadFailed = false
    @State private var card: LookupCard?
    @State private var chromeVisible = true
    @State private var showGestureHint = false
    @State private var showSettings = false
    @State private var showChapters = false
    @State private var toast: Toast?
    @State private var dictionaryTerm: DictionaryTerm?
    @State private var breakdown: BreakdownRequest?

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .paper }

    private var style: ReaderStyle {
        ReaderStyle(fontSize: fontSize,
                    font: ReaderFont(rawValue: fontRaw) ?? .newYork,
                    lineSpacing: lineSpacing,
                    theme: theme)
    }

    private var vocabularySet: Set<String> {
        Set(vocabulary.filter { !$0.isPhrase }.map(\.word))
    }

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
                    chromeVisible: chromeVisible,
                    onWord: showWord,
                    onSentence: showSentence,
                    onDismiss: { withAnimation(.snappy(duration: 0.2)) { card = nil } },
                    onProgress: { book.chapterProgress = $0 },
                    onChrome: { visible in withAnimation(.easeInOut(duration: 0.25)) { chromeVisible = visible } }
                )
                .ignoresSafeArea()
            } else if loadFailed {
                ContentUnavailableView("Не удалось открыть книгу", systemImage: "book.closed",
                                       description: Text("Попробуйте импортировать файл заново."))
            } else {
                ProgressView()
            }

            popoverLayer

            if card == nil, let content {
                Group {
                    if chromeVisible {
                        bottomBar(content: content)
                    } else {
                        menuButton
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if showGestureHint {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { showGestureHint = false }
                GestureHintView { dontShowAgain in
                    if dontShowAgain { gestureHintSeen = true }
                    withAnimation { showGestureHint = false }
                }
                .frame(maxHeight: .infinity)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let toast {
                ToastView(toast: toast).padding(.top, 8)
            }
        }
        .navigationTitle(content.map { $0.chapters[chapterIndex].title } ?? book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(chromeVisible ? .visible : .hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(!chromeVisible)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showChapters = true } label: { Image(systemName: "list.bullet") }
                    .accessibilityLabel("Оглавление")
                Button { showSettings = true } label: { Image(systemName: "textformat.size") }
                    .accessibilityLabel("Настройки текста")
                Button { withAnimation { showGestureHint = true } } label: { Image(systemName: "hand.tap") }
                    .accessibilityLabel("Жесты")
            }
        }
        .animation(.easeInOut(duration: 0.25), value: chromeVisible)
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
        .sheet(item: $breakdown) { request in
            SentenceBreakdownView(request: request)
        }
        .sensoryFeedback(.success, trigger: toast?.id)
        .task { await load() }
    }

    // MARK: Popover

    private var popoverLayer: some View {
        GeometryReader { geo in
            if let card {
                let frame = geo.frame(in: .global)
                let anchor = card.anchor.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let width = min(geo.size.width - 24, 520)
                let x = min(max(anchor.midX - width / 2, 12), geo.size.width - width - 12)
                let below = anchor.maxY < geo.size.height * 0.55
                let popover = TranslationPopover(
                    card: card,
                    tint: Color(uiColor: theme.popover),
                    arrowOnTop: below,
                    arrowX: anchor.midX - x,
                    isInLearning: isInLearning(card),
                    isFavorite: isFavorite(card),
                    examples: { word in
                        guard let content else { return [] }
                        return TextTools.examples(of: word, in: content, excluding: card.context)
                    },
                    onAddToLearning: { addToLearning(card, translation: $0, contextTranslation: $1) },
                    onToggleFavorite: { toggleFavorite(card, translation: $0) },
                    onExplain: { dictionaryTerm = DictionaryTerm(term: card.lemma ?? card.text) },
                    onBreakdown: { translation in
                        breakdown = BreakdownRequest(sentence: card.text, translation: translation, bookTitle: book.title)
                    }
                )
                .frame(width: width)
                .id(card.id)

                if below {
                    popover
                        .offset(x: x, y: anchor.maxY + 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    popover
                        .frame(height: max(anchor.minY - 2, 140), alignment: .bottom)
                        .offset(x: x)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }
            }
        }
        .ignoresSafeArea()
        .animation(.snappy(duration: 0.22), value: card?.id)
    }

    // MARK: Bottom

    private var menuButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { chromeVisible = true }
        } label: {
            Image(systemName: "book.pages")
                .font(.body.weight(.medium))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .opacity(0.75)
        .padding(.bottom, 4)
        .accessibilityLabel("Меню чтения")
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
            if !gestureHintSeen {
                try? await Task.sleep(for: .milliseconds(400))
                withAnimation(.spring) { showGestureHint = true }
            }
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
        let hasRange = sentence.wordRange.location != NSNotFound
        let lexical = hasRange ? TextTools.lexicalInfo(for: sentence.wordRange, in: sentence.text) : TextTools.LexicalInfo()
        card = LookupCard(kind: .word, text: cleaned, context: sentence.text,
                          wordRangeInContext: hasRange ? sentence.wordRange : nil,
                          lemma: lexical.lemma, partOfSpeech: lexical.partOfSpeech,
                          anchor: info.anchor)
    }

    private func showSentence(_ info: SentenceTapInfo) {
        card = LookupCard(kind: .sentence, text: info.text, context: info.paragraph,
                          wordRangeInContext: nil, anchor: info.anchor)
    }

    private func isInLearning(_ card: LookupCard) -> Bool {
        if card.kind == .word { return vocabularySet.contains(card.text.lowercased()) }
        return vocabulary.contains { $0.isPhrase && $0.word == card.text }
    }

    private func addToLearning(_ card: LookupCard, translation: String, contextTranslation: String?) {
        guard !isInLearning(card) else { return }
        if card.kind == .word {
            modelContext.insert(VocabWord(word: card.text.lowercased(), translation: translation, lemma: card.lemma,
                                          partOfSpeech: card.partOfSpeech, context: card.context,
                                          contextTranslation: contextTranslation, bookTitle: book.title))
            showToast("Слово добавлено в «Учить»", systemImage: "graduationcap.fill")
        } else {
            modelContext.insert(VocabWord(word: card.text, translation: translation, lemma: nil, partOfSpeech: nil,
                                          context: card.context, contextTranslation: nil, bookTitle: book.title,
                                          isPhrase: true))
            showToast("Фраза добавлена в «Учить»", systemImage: "graduationcap.fill")
        }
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
