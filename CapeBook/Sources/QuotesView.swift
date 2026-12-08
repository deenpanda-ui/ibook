import SwiftUI

/// Цитаты сгруппированы по книгам: строка «Книга — N цитат», по нажатию раскрываются все цитаты книги.
struct QuotesView: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    @State private var openBooks: Set<UUID> = []      // раскрытые книги
    @State private var openQuotes: Set<UUID> = []     // развёрнутые длинные цитаты
    @State private var showRandom = false
    private static let longQuote = 420               // длиннее — показываем начало и «Развернуть»

    private struct Group: Identifiable {
        let id: UUID
        let title: String
        let author: String
        let quotes: [Quote]
        let reflection: String?
    }

    private var matching: [Quote] {
        guard !query.isEmpty else { return store.quotes }
        return store.quotes.filter {
            $0.text.localizedCaseInsensitiveContains(query) || $0.bookTitle.localizedCaseInsensitiveContains(query)
        }
    }
    private var groups: [Group] {
        var order: [UUID] = []
        var map: [UUID: [Quote]] = [:]
        for q in matching {
            if map[q.bookID] == nil { order.append(q.bookID) }
            map[q.bookID, default: []].append(q)
        }
        var result = order.map { id in
            let qs = map[id]!
            return Group(id: id, title: qs[0].bookTitle, author: qs[0].bookAuthor, quotes: qs, reflection: store.book(id)?.reflection)
        }
        // книги, где есть только «Моя рефлексия» без цитат
        for b in store.books where b.reflection != nil && map[b.id] == nil {
            if query.isEmpty || b.reflection!.localizedCaseInsensitiveContains(query) || b.title.localizedCaseInsensitiveContains(query) {
                result.append(Group(id: b.id, title: b.title, author: b.author, quotes: [], reflection: b.reflection))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                if !store.quotes.isEmpty && query.isEmpty {   // случайная цитата
                    Section {
                        Button { showRandom = true } label: {
                            Label("Случайная цитата", systemImage: "shuffle")
                                .font(.headline)
                                .foregroundStyle(.green)
                        }
                    }
                }
                ForEach(groups) { g in
                    Section {
                        let open = openBooks.contains(g.id) || !query.isEmpty
                        Button {
                            withAnimation(.snappy) {
                                if openBooks.contains(g.id) { openBooks.remove(g.id) } else { openBooks.insert(g.id) }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.title.isEmpty ? "Без названия" : g.title)
                                        .font(.headline).foregroundStyle(.primary).lineLimit(2)
                                    if !g.author.isEmpty {
                                        Text(g.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                                if !g.quotes.isEmpty {
                                Text("\(g.quotes.count)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(Color.green.opacity(0.25), in: Capsule())
                                }
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(open ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if open {
                            if let r = g.reflection { reflectionRow(r, title: g.title) }
                            ForEach(g.quotes) { q in quoteRow(q) }
                        }
                    }
                }
            }
            .overlay {
                if store.quotes.isEmpty && !store.books.contains(where: { $0.reflection != nil }) {
                    ContentUnavailableView("Пока нет цитат", systemImage: "quote.opening",
                                           description: Text("Выделите текст в книге и нажмите «В цитаты»."))
                } else if !query.isEmpty && groups.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, prompt: "Поиск по цитатам")
            .navigationTitle("Цитаты")
            .onAppear(perform: openRequestedBook)
            .onChange(of: store.quotesFilter) { _, _ in openRequestedBook() }
            .sheet(isPresented: $showRandom) {
                RandomQuoteView(quotes: store.quotes)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    /// «Цитаты из книги» из библиотеки — раскрыть эту книгу
    private func openRequestedBook() {
        guard let id = store.quotesFilter else { return }
        openBooks.insert(id)
        store.quotesFilter = nil
    }

    /// Блок «Моя рефлексия» — мысли о книге после прочтения
    private func reflectionRow(_ text: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Моя рефлексия", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            Text(text).font(.custom("Literata-Regular", size: 18)).lineSpacing(2)
        }
        .padding(.vertical, 6)
        .listRowBackground(Color.green.opacity(0.10))
        .contextMenu {
            Button { UIPasteboard.general.string = text } label: { Label("Скопировать", systemImage: "doc.on.doc") }
            ShareLink(item: "Моя рефлексия о книге «\(title)»\n\n" + text) { Label("Поделиться", systemImage: "square.and.arrow.up") }
        }
    }

    private func quoteRow(_ q: Quote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let isLong = q.text.count > Self.longQuote
            let open = openQuotes.contains(q.id)
            Text(q.text)
                .font(.custom("Times New Roman", size: 21))
                .lineSpacing(2)
                .lineLimit(isLong && !open ? 8 : nil)
            if isLong {
                Button {
                    withAnimation(.snappy) {
                        if open { openQuotes.remove(q.id) } else { openQuotes.insert(q.id) }
                    }
                } label: {
                    Label(open ? "Свернуть" : "Развернуть", systemImage: open ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                }
                .buttonStyle(.borderless)
            }
            Text(q.createdAt.formatted(.dateTime.day().month().year()))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .contextMenu {
            Button { UIPasteboard.general.string = q.signed } label: { Label("Скопировать", systemImage: "doc.on.doc") }
            ShareLink(item: q.signed) { Label("Поделиться", systemImage: "square.and.arrow.up") }
            Button(role: .destructive) { withAnimation { store.deleteQuote(q) } } label: { Label("Удалить", systemImage: "trash") }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { withAnimation { store.deleteQuote(q) } } label: {
                Label("Удалить", systemImage: "trash").labelStyle(.iconOnly)
            }
            .tint(.red)
            ShareLink(item: q.signed) { Label("Поделиться", systemImage: "square.and.arrow.up").labelStyle(.iconOnly) }
                .tint(.green)
        }
    }
}

/// Случайная цитата из всех книг и кнопка «Следующая цитата»
struct RandomQuoteView: View {
    let quotes: [Quote]
    @State private var current: Quote?

    private func next() {
        let others = quotes.filter { $0.id != current?.id }
        current = others.randomElement() ?? current
    }

    var body: some View {
        NavigationStack {
            if let quote = current { content(quote) }
        }
        .onAppear { if current == nil { current = quotes.randomElement() } }
    }

    private func content(_ quote: Quote) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "quote.opening").font(.largeTitle).foregroundStyle(.green.opacity(0.7))
                    Text(quote.text)
                        .font(.custom("Times New Roman", size: 23))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 2) {
                        if !quote.bookTitle.isEmpty { Text("«\(quote.bookTitle)»").font(.headline) }
                        if !quote.bookAuthor.isEmpty { Text(quote.bookAuthor).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
                .id(quote.id)
                .transition(.opacity)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    ShareLink(item: quote.signed) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { next() }
                    } label: {
                        Label("Следующая цитата", systemImage: "arrow.forward")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.green)
                }
                .padding(.horizontal, 18).padding(.bottom, 10)
            }
            .navigationTitle("Случайная цитата")
            .navigationBarTitleDisplayMode(.inline)
    }
}
