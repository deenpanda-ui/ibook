import SwiftUI
import SwiftData

enum VocabFilter: String, CaseIterable, Identifiable {
    case all, due, new, learning, learned
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Все"
        case .due: "Повторить"
        case .new: "Новые"
        case .learning: "Изучаю"
        case .learned: "Выучено"
        }
    }
}

struct TrainingSession: Identifiable {
    let id = UUID()
    let words: [VocabWord]
}

/// Раздел «Учить слова».
struct VocabularyView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \VocabWord.addedAt, order: .reverse) private var words: [VocabWord]

    @State private var filter: VocabFilter = .all
    @State private var search = ""
    @State private var training: TrainingSession?
    @State private var selected: VocabWord?

    private var due: [VocabWord] { words.filter(\.isDue) }
    private var learnedCount: Int { words.filter { $0.status == .learned }.count }

    private var filtered: [VocabWord] {
        let base: [VocabWord]
        switch filter {
        case .all: base = words
        case .due: base = due
        case .new: base = words.filter { $0.status == .new }
        case .learning: base = words.filter { $0.status == .learning }
        case .learned: base = words.filter { $0.status == .learned }
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.word.localizedCaseInsensitiveContains(query) || $0.translation.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    header
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(VocabFilter.allCases) { item in
                                    Button {
                                        withAnimation(.snappy) { filter = item }
                                    } label: {
                                        Text(item.title).font(.subheadline.weight(.medium))
                                    }
                                    .modifier(SelectableGlass(selected: filter == item))
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label(words.isEmpty ? "Словарь пуст" : "Ничего не найдено", systemImage: "graduationcap")
                    } description: {
                        Text(words.isEmpty
                             ? "Нажмите на слово во время чтения и выберите «Учить» — оно появится здесь."
                             : "Попробуйте другой фильтр или запрос.")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section("\(filtered.count) \(wordsSuffix(filtered.count))") {
                        ForEach(filtered) { word in
                            Button { selected = word } label: {
                                VocabRow(word: word)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    modelContext.delete(word)
                                } label: { Label("Удалить", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    Speaker.shared.speak(word.word)
                                } label: { Label("Озвучить", systemImage: "speaker.wave.2.fill") }
                                .tint(.indigo)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AmbientBackground() }
            .navigationTitle("Учить слова")
            .searchable(text: $search, prompt: "Поиск слова или перевода")
            .sheet(item: $selected) { word in
                VocabDetailView(word: word)
            }
            .fullScreenCover(item: $training) { session in
                FlashcardsView(session: session)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                StatChip(value: "\(words.count)", title: "Всего", systemImage: "text.book.closed.fill", tint: .indigo)
                StatChip(value: "\(due.count)", title: "К повтору", systemImage: "clock.arrow.circlepath", tint: .orange)
                StatChip(value: "\(learnedCount)", title: "Выучено", systemImage: "checkmark.seal.fill", tint: .green)
            }
            Button(action: startTraining) {
                Label(due.isEmpty ? "Повторить все слова" : "Тренировка · \(min(due.count, 20)) слов",
                      systemImage: "rectangle.on.rectangle.angled")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(words.isEmpty)
        }
    }

    private func startTraining() {
        let pool = due.isEmpty ? words : due
        let selection = Array(pool.shuffled().prefix(20))
        guard !selection.isEmpty else { return }
        training = TrainingSession(words: selection)
    }

    private func wordsSuffix(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "слово" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "слова" }
        return "слов"
    }
}

struct VocabRow: View {
    let word: VocabWord

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(word.word)
                        .font(.system(.headline, design: .serif))
                    if let pos = word.partOfSpeech {
                        Text(pos).font(.caption2).foregroundStyle(.secondary)
                    }
                    if word.isDue && word.status != .new {
                        Image(systemName: "clock.fill").font(.caption2).foregroundStyle(.orange)
                    }
                }
                Text(word.translation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if !word.context.isEmpty {
                    Text(word.context)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ProgressDots(box: word.box)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// Карточка слова.
struct VocabDetailView: View {
    @Bindable var word: VocabWord
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(TranslationService.self) private var translator
    @State private var isTranslating = false
    @State private var dictionaryTerm: DictionaryTerm?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(word.word)
                            .font(.system(.largeTitle, design: .serif, weight: .bold))
                        Spacer()
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Button { Speaker.shared.speak(word.word) } label: {
                                    Image(systemName: "speaker.wave.2.fill").frame(width: 22, height: 22)
                                }
                                Button { dictionaryTerm = DictionaryTerm(term: word.lemma ?? word.word) } label: {
                                    Image(systemName: "character.book.closed").frame(width: 22, height: 22)
                                }
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                        }
                    }

                    HStack(spacing: 8) {
                        GlassTag(text: word.status.title, tint: word.status.color)
                        if let pos = word.partOfSpeech { GlassTag(text: pos) }
                        if let lemma = word.lemma, lemma != word.word { GlassTag(text: "форма: \(lemma)") }
                    }

                    Text(word.translation)
                        .font(.title2.weight(.medium))
                        .textSelection(.enabled)

                    if !word.context.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Контекст", systemImage: "text.quote")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ContextText(context: word.context, word: word.word, font: .system(.body, design: .serif))
                            if let contextTranslation = word.contextTranslation {
                                Text(contextTranslation).foregroundStyle(.secondary)
                            } else {
                                Button {
                                    Task { await translateContext() }
                                } label: {
                                    Label(isTranslating ? "Перевожу…" : "Перевести предложение", systemImage: "text.bubble")
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .disabled(isTranslating)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.thinMaterial, in: .rect(cornerRadius: 22))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        info("Книга", word.bookTitle, "book.closed")
                        info("Добавлено", word.addedAt.formatted(date: .abbreviated, time: .omitted), "calendar")
                        info("Повторений", "\(word.reviewCount), верно \(word.correctCount)", "checkmark.circle")
                        info("Следующее повторение",
                             word.isDue ? "сейчас" : word.nextReview.formatted(.relative(presentation: .named)),
                             "clock")
                    }
                    .font(.subheadline)

                    GlassEffectContainer(spacing: 10) {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                Button { word.markLearned() } label: {
                                    Label("Я знаю это слово", systemImage: "checkmark.seal").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .tint(.green)
                                Button { word.resetProgress() } label: {
                                    Label("Сбросить", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                            }
                            Button(role: .destructive) {
                                modelContext.delete(word)
                                dismiss()
                            } label: {
                                Label("Удалить из словаря", systemImage: "trash").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                            .tint(.red)
                        }
                        .controlSize(.large)
                    }
                }
                .padding(24)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .sheet(item: $dictionaryTerm) { term in
                DictionaryView(term: term.term).ignoresSafeArea()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func info(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }

    private func translateContext() async {
        isTranslating = true
        defer { isTranslating = false }
        if let result = try? await translator.translate(word.context) {
            word.contextTranslation = result
        }
    }
}
