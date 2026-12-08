import SwiftUI
import SwiftData

/// Режим чтения: страницы листаются вбок, свайп вниз открывает меню.
struct ReaderView: View {
    @Bindable var book: Book

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Query private var vocabulary: [VocabWord]
    @Query private var favorites: [FavoriteItem]

    @AppStorage(ReaderPrefs.fontSize) private var fontSize = ReaderPrefs.Defaults.fontSize
    @AppStorage(ReaderPrefs.font) private var fontRaw = ReaderPrefs.Defaults.font
    @AppStorage(ReaderPrefs.lineSpacing) private var lineSpacing = ReaderPrefs.Defaults.lineSpacing
    @AppStorage(ReaderPrefs.sideMargin) private var sideMargin = ReaderPrefs.Defaults.sideMargin
    @AppStorage(ReaderPrefs.verticalMargin) private var verticalMargin = ReaderPrefs.Defaults.verticalMargin
    @AppStorage(ReaderPrefs.dayTheme) private var dayThemeID = "original"
    @AppStorage(ReaderPrefs.nightTheme) private var nightThemeID = "graphite"
    @AppStorage(ReaderPrefs.customDayBG) private var customDayBG = "F0F0F0"
    @AppStorage(ReaderPrefs.customDayText) private var customDayText = "141414"
    @AppStorage(ReaderPrefs.customNightBG) private var customNightBG = "2E2E2E"
    @AppStorage(ReaderPrefs.customNightText) private var customNightText = "E8E8E8"
    @AppStorage(ReaderPrefs.tapTranslatesSentence) private var tapTranslatesSentence = true
    @AppStorage("reader.gestureHintSeen") private var gestureHintSeen = false

    @State private var content: BookContent?
    @State private var loadFailed = false
    @State private var card: LookupCard?
    @State private var menuVisible = false
    @State private var previewThemeID: String?
    @State private var page = 0
    @State private var pageCount = 1
    @State private var showGestureHint = false
    @State private var showSettings = false
    @State private var showChapters = false
    @State private var showCustomColors = false
    @State private var toast: Toast?
    @State private var dictionaryTerm: DictionaryTerm?
    @State private var breakdown: BreakdownRequest?
    @State private var aiRequest: AIRequest?

    private var isDark: Bool { colorScheme == .dark }

    private var themeID: String { isDark ? nightThemeID : dayThemeID }

    private var theme: ReaderTheme {
        ReaderTheme.resolve(id: previewThemeID ?? themeID, dark: isDark,
                            customBG: isDark ? customNightBG : customDayBG,
                            customText: isDark ? customNightText : customDayText)
    }

    /// Темы текущего режима (день/ночь) + пользовательская.
    private var themeCycle: [String] {
        ReaderTheme.themes(dark: isDark).map(\.id) + [ReaderTheme.customID]
    }

    private var style: ReaderStyle {
        ReaderStyle(fontSize: fontSize,
                    font: ReaderFont(rawValue: fontRaw) ?? .newYork,
                    lineSpacing: lineSpacing,
                    sideMargin: sideMargin,
                    verticalMargin: verticalMargin,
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
                    menuVisible: menuVisible,
                    tapTranslatesSentence: tapTranslatesSentence,
                    onWord: showWord,
                    onSentence: showSentence,
                    onDismiss: { withAnimation(.snappy(duration: 0.2)) { card = nil } },
                    onPage: { current, total in
                        page = current
                        pageCount = total
                        book.chapterProgress = total > 1 ? Double(current) / Double(total - 1) : 0
                    },
                    onMenu: { visible in setMenu(visible) },
                    onNextChapter: { goToChapter(chapterIndex + 1, atEnd: false) },
                    onPreviousChapter: { goToChapter(chapterIndex - 1, atEnd: true) }
                )
                .ignoresSafeArea()
            } else if loadFailed {
                ContentUnavailableView("Не удалось открыть книгу", systemImage: "book.closed",
                                       description: Text("Попробуйте импортировать файл заново."))
            } else {
                ProgressView()
            }

            if !menuVisible && card == nil && content != nil {
                pageIndicator
            }

            popoverLayer

            if menuVisible {
                menuOverlay
                    .transition(.opacity)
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
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(!menuVisible)
        .animation(.easeInOut(duration: 0.22), value: menuVisible)
        .sheet(isPresented: $showSettings) {
            ReaderSettingsView()
        }
        .sheet(isPresented: $showChapters) {
            ChaptersView(titles: content?.chapters.map(\.title) ?? book.chapterTitles,
                         current: chapterIndex,
                         onSelect: { goToChapter($0, atEnd: false) })
        }
        .sheet(isPresented: $showCustomColors) {
            CustomColorsView(isDark: isDark) {
                if isDark { nightThemeID = ReaderTheme.customID } else { dayThemeID = ReaderTheme.customID }
                previewThemeID = nil
            }
        }
        .sheet(item: $dictionaryTerm) { term in
            DictionaryView(term: term.term).ignoresSafeArea()
        }
        .sheet(item: $breakdown) { request in
            SentenceBreakdownView(request: request)
        }
        .sheet(item: $aiRequest) { request in
            AIExplainView(request: request)
        }
        .sensoryFeedback(.success, trigger: toast?.id)
        .task { await load() }
    }

    // MARK: Номер страницы

    private var pageIndicator: some View {
        Text("\(page + 1) / \(pageCount)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Color(uiColor: theme.secondaryText))
            .padding(.bottom, 6)
            .allowsHitTesting(false)
    }

    // MARK: Меню (свайп вниз)

    private var menuOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Label("Назад", systemImage: "chevron.left")
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glass)
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button { showChapters = true } label: {
                            Image(systemName: "list.bullet").frame(width: 22, height: 22)
                        }
                        .accessibilityLabel("Оглавление")
                        Button { showSettings = true } label: {
                            Image(systemName: "textformat.size").frame(width: 22, height: 22)
                        }
                        .accessibilityLabel("Настройки чтения")
                        Button { withAnimation { showGestureHint = true } } label: {
                            Image(systemName: "hand.tap").frame(width: 22, height: 22)
                        }
                        .accessibilityLabel("Жесты")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)

            Spacer()

            VStack(spacing: 12) {
                if let content {
                    Text("\(content.chapters[chapterIndex].title) · стр. \(page + 1) из \(pageCount)")
                        .font(.footnote)
                        .foregroundStyle(Color(uiColor: theme.secondaryText))
                        .lineLimit(1)
                }

                // Переключатель тем с живым предпросмотром.
                HStack {
                    Button { cycleTheme(-1) } label: {
                        Image(systemName: "chevron.left").font(.title3.weight(.medium)).frame(width: 44, height: 44)
                    }
                    Spacer()
                    Text(theme.name)
                        .font(.headline)
                        .contentTransition(.opacity)
                    Spacer()
                    Button { cycleTheme(1) } label: {
                        Image(systemName: "chevron.right").font(.title3.weight(.medium)).frame(width: 44, height: 44)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .glassEffect(.regular.interactive(), in: .capsule)

                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        Button { showCustomColors = true } label: {
                            Label("Свои цвета", systemImage: "paintpalette")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.glass)
                        Button { applyTheme() } label: {
                            Text("Применить").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .controlSize(.large)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
        }
        .foregroundStyle(Color(uiColor: theme.text))
    }

    private func setMenu(_ visible: Bool) {
        if !visible { previewThemeID = nil }
        withAnimation(.easeInOut(duration: 0.22)) {
            menuVisible = visible
            if visible { card = nil }
        }
    }

    private func cycleTheme(_ step: Int) {
        let cycle = themeCycle
        let current = cycle.firstIndex(of: previewThemeID ?? themeID) ?? 0
        let next = (current + step + cycle.count) % cycle.count
        withAnimation(.easeInOut(duration: 0.25)) { previewThemeID = cycle[next] }
    }

    private func applyTheme() {
        if let previewThemeID {
            if isDark { nightThemeID = previewThemeID } else { dayThemeID = previewThemeID }
        }
        setMenu(false)
    }

    // MARK: Пузырь перевода

    private var popoverLayer: some View {
        GeometryReader { geo in
            if let card {
                let frame = geo.frame(in: .global)
                let anchor = card.anchor.offsetBy(dx: -frame.minX, dy: -frame.minY)
                let width = min(geo.size.width - 24, 520)
                let x = min(max(anchor.midX - width / 2, 12), geo.size.width - width - 12)
                // Свободное место под и над предложением (с учётом выреза и нижнего края).
                let spaceBelow = geo.size.height - anchor.maxY - 34
                let spaceAbove = anchor.minY - 54
                let needed: CGFloat = card.kind == .word ? 190 : 150
                let below = spaceBelow >= needed || (spaceAbove < needed && spaceBelow >= spaceAbove)
                let space = max(below ? spaceBelow : spaceAbove, 110)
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
                    },
                    onAI: {
                        aiRequest = AIRequest(kind: card.kind == .word ? .word : .sentence, text: card.text,
                                              context: card.context, lemma: card.lemma,
                                              partOfSpeech: card.partOfSpeech, bookTitle: book.title)
                    },
                    maxTextHeight: max(44, min(240, space - 96))
                )
                .frame(width: width)
                .frame(maxHeight: space, alignment: below ? .top : .bottom)
                .id(card.id)

                if below {
                    popover
                        .offset(x: x, y: anchor.maxY + 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    popover
                        .frame(height: max(anchor.minY - 2, space), alignment: .bottom)
                        .offset(x: x)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }
            }
        }
        .ignoresSafeArea()
        .animation(.snappy(duration: 0.22), value: card?.id)
    }

    // MARK: Действия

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

    private func goToChapter(_ index: Int, atEnd: Bool) {
        guard let content, content.chapters.indices.contains(index) else { return }
        card = nil
        book.chapterProgress = atEnd ? 1 : 0
        book.currentChapter = index
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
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
