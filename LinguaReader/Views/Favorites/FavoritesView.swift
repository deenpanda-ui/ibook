import SwiftUI
import SwiftData

enum FavoriteFilter: String, CaseIterable, Identifiable {
    case all, words, sentences
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Все"
        case .words: "Слова"
        case .sentences: "Предложения"
        }
    }
}

/// Раздел «Избранное»: слова и предложения с переводом.
struct FavoritesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FavoriteItem.addedAt, order: .reverse) private var items: [FavoriteItem]
    @Query private var vocabulary: [VocabWord]

    @State private var filter: FavoriteFilter = .all
    @State private var search = ""

    private var filtered: [FavoriteItem] {
        let base: [FavoriteItem]
        switch filter {
        case .all: base = items
        case .words: base = items.filter { $0.kind == .word }
        case .sentences: base = items.filter { $0.kind == .sentence }
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.text.localizedCaseInsensitiveContains(query) || $0.translation.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    Picker("Тип", selection: $filter) {
                        ForEach(FavoriteFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 6)

                    if filtered.isEmpty {
                        ContentUnavailableView {
                            Label(items.isEmpty ? "Пока пусто" : "Ничего не найдено", systemImage: "star")
                        } description: {
                            Text(items.isEmpty
                                 ? "Во время чтения нажмите на слово или выделите предложение, затем — «Избранное»."
                                 : "Попробуйте другой фильтр или запрос.")
                        }
                        .padding(.top, 40)
                    } else {
                        ForEach(filtered) { item in
                            FavoriteCard(
                                item: item,
                                isInVocabulary: vocabulary.contains { $0.word == item.text.lowercased() },
                                onLearn: { addToVocabulary(item) },
                                onDelete: { withAnimation { modelContext.delete(item) } }
                            )
                            .transition(.scale(scale: 0.95).combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background { AmbientBackground() }
            .navigationTitle("Избранное")
            .searchable(text: $search, prompt: "Поиск в избранном")
        }
    }

    private func addToVocabulary(_ item: FavoriteItem) {
        let key = item.text.lowercased()
        guard !vocabulary.contains(where: { $0.word == key }) else { return }
        modelContext.insert(VocabWord(word: key, translation: item.translation, lemma: nil, partOfSpeech: nil,
                                      context: item.context, contextTranslation: nil, bookTitle: item.bookTitle))
    }
}

struct FavoriteCard: View {
    let item: FavoriteItem
    let isInVocabulary: Bool
    var onLearn: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GlassTag(text: item.kind == .word ? "Слово" : "Предложение",
                         systemImage: item.kind == .word ? "textformat.abc" : "text.quote",
                         tint: item.kind == .word ? .indigo : .teal)
                Spacer()
                Button { Speaker.shared.speak(item.text) } label: {
                    Image(systemName: "speaker.wave.2.fill")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Озвучить")
                Menu {
                    Button { UIPasteboard.general.string = "\(item.text) — \(item.translation)" } label: {
                        Label("Копировать", systemImage: "doc.on.doc")
                    }
                    ShareLink(item: "\(item.text)\n— \(item.translation)") {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                    if item.kind == .word && !isInVocabulary {
                        Button(action: onLearn) { Label("Учить слово", systemImage: "graduationcap") }
                    }
                    Button(role: .destructive, action: onDelete) { Label("Удалить", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }

            Text(item.text)
                .font(item.kind == .word
                      ? .system(.title2, design: .serif, weight: .semibold)
                      : .system(.body, design: .serif))
                .textSelection(.enabled)

            Text(item.translation)
                .font(item.kind == .word ? .headline : .callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if item.kind == .word && !item.context.isEmpty {
                ContextText(context: item.context, word: item.text, font: .system(.footnote, design: .serif))
                    .foregroundStyle(.tertiary)
                    .lineLimit(3)
            }

            HStack(spacing: 6) {
                if !item.bookTitle.isEmpty {
                    Image(systemName: "book.closed")
                    Text(item.bookTitle).lineLimit(1)
                    Text("·")
                }
                Text(item.addedAt.formatted(date: .abbreviated, time: .omitted))
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 26))
        .overlay {
            RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        }
        .contextMenu {
            Button { UIPasteboard.general.string = "\(item.text) — \(item.translation)" } label: {
                Label("Копировать", systemImage: "doc.on.doc")
            }
            Button(role: .destructive, action: onDelete) { Label("Удалить", systemImage: "trash") }
        }
    }
}
