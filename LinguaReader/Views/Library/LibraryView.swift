import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Библиотека: продолжить чтение, статистика, сетка книг, импорт FB2/EPUB.
struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @Query(sort: \Book.addedAt, order: .reverse) private var books: [Book]
    @Query private var words: [VocabWord]
    @Query private var favorites: [FavoriteItem]

    @State private var path: [Book] = []
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var importError: String?
    @State private var bookToDelete: Book?
    @State private var bugReport: BugReportRequest?

    private var continueBook: Book? {
        books.filter { $0.lastOpenedAt != nil }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if books.isEmpty {
                        emptyState
                    } else {
                        stats
                        if let book = continueBook {
                            ContinueReadingCard(book: book) { path.append(book) }
                        }
                        Text("Мои книги")
                            .font(.title2.weight(.bold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 18)],
                                  alignment: .leading, spacing: 26) {
                            ForEach(books) { book in
                                NavigationLink(value: book) {
                                    BookGridItem(book: book)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) { bookToDelete = book } label: {
                                        Label("Удалить книгу", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background { AmbientBackground() }
            .navigationTitle("Библиотека")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showImporter = true } label: {
                            Label("Импорт книги (FB2, EPUB)", systemImage: "doc.badge.plus")
                        }
                        Button { Task { await importSample() } } label: {
                            Label("Добавить пример книги", systemImage: "sparkles")
                        }
                        Divider()
                        Button { bugReport = BugReportRequest() } label: {
                            Label("Сообщить об ошибке", systemImage: "ladybug")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Добавить книгу")
                }
            }
            .navigationDestination(for: Book.self) { book in
                ReaderView(book: book)
            }
            .onChange(of: router.bookToOpen) { _, book in openRequestedBook(book) }
            .onAppear { openRequestedBook(router.bookToOpen) }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: BookParser.supportedTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    Task { await importFiles(urls) }
                case .failure(let error):
                    importError = error.localizedDescription
                    ErrorLog.record(error.localizedDescription, context: "Выбор файла")
                }
            }
            .alert("Не удалось добавить книгу",
                   isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("Сообщить разработчику") {
                    bugReport = BugReportRequest(prefilled: "Не открывается книга.\n\(importError ?? "")")
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .sheet(item: $bugReport) { request in
                BugReportView(prefilled: request.prefilled)
            }
            .confirmationDialog("Удалить книгу?",
                                isPresented: Binding(get: { bookToDelete != nil }, set: { if !$0 { bookToDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    if let bookToDelete { modelContext.delete(bookToDelete) }
                    bookToDelete = nil
                }
            } message: {
                Text("Слова и избранное из этой книги сохранятся.")
            }
            .overlay {
                if isImporting {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("Загружаю книгу…").font(.callout.weight(.medium))
                    }
                    .padding(28)
                    .glassEffect(.regular, in: .rect(cornerRadius: 26))
                }
            }
        }
    }

    // MARK: Sections

    private var stats: some View {
        HStack(spacing: 12) {
            StatChip(value: "\(books.count)", title: "Книг", systemImage: "books.vertical.fill", tint: .indigo)
            StatChip(value: "\(words.count)", title: "Слов", systemImage: "graduationcap.fill", tint: .orange)
            StatChip(value: "\(favorites.count)", title: "Избранное", systemImage: "star.fill", tint: .pink)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 54))
                .foregroundStyle(.tint)
                .padding(26)
                .glassEffect(.regular, in: .circle)
            Text("Читайте на английском")
                .font(.title2.weight(.bold))
            Text("Добавьте книгу в формате FB2 или EPUB. Коснитесь предложения — увидите перевод, дважды коснитесь слова — словарную статью. Сохраняйте слова и фразы и учите их с интервальным повторением.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            GlassEffectContainer(spacing: 12) {
                VStack(spacing: 12) {
                    Button { showImporter = true } label: {
                        Label("Импортировать книгу", systemImage: "doc.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    Button { Task { await importSample() } } label: {
                        Label("Открыть пример", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                .controlSize(.large)
            }
        }
        .padding(28)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    // MARK: Import

    /// Книга, пришедшая через «Открыть в Montara», открывается сразу в режиме чтения.
    private func openRequestedBook(_ book: Book?) {
        guard let book else { return }
        router.bookToOpen = nil
        path = [book]
    }

    private func importFiles(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                try await addBook(data: data, fileName: url.lastPathComponent)
            } catch {
                importError = "«\(url.lastPathComponent)»: \(error.localizedDescription)"
                ErrorLog.record(error.localizedDescription, context: "Импорт \(url.lastPathComponent)")
            }
        }
    }

    private func importSample() async {
        isImporting = true
        defer { isImporting = false }
        do {
            try await addBook(data: SampleBook.data, fileName: SampleBook.fileName)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func addBook(data: Data, fileName: String) async throws {
        let (parsed, contentData) = try await BookParser.makeBook(from: data, fileName: fileName)
        let book = Book(parsed: parsed, contentData: contentData)
        withAnimation(.spring) { modelContext.insert(book) }
    }
}

// MARK: - Cards

struct ContinueReadingCard: View {
    let book: Book
    var onContinue: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            BookCoverView(title: book.title, author: book.author, coverData: book.coverData)
                .frame(width: 84)
            VStack(alignment: .leading, spacing: 8) {
                Text("Продолжить чтение")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(book.title)
                    .font(.system(.headline, design: .serif))
                    .lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                ProgressView(value: book.progress)
                    .tint(.accentColor)
                HStack {
                    Text("\(Int(book.progress * 100))% · глава \(min(book.currentChapter + 1, max(book.chapterCount, 1))) из \(book.chapterCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button(action: onContinue) {
                        Image(systemName: "book.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Продолжить")
                }
            }
        }
        .padding(16)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
        .contentShape(.rect(cornerRadius: 28))
        .onTapGesture(perform: onContinue)
    }
}

struct BookGridItem: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BookCoverView(title: book.title, author: book.author, coverData: book.coverData)
                .overlay(alignment: .topTrailing) {
                    Text(book.format)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassEffect(.regular, in: .capsule)
                        .padding(8)
                }
            Text(book.title)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .lineLimit(2)
            if !book.author.isEmpty {
                Text(book.author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            ProgressView(value: book.progress)
                .tint(book.progress >= 0.99 ? .green : .accentColor)
                .scaleEffect(y: 0.7)
        }
        .contentShape(Rectangle())
    }
}

/// Обложка из файла или сгенерированная из названия.
struct BookCoverView: View {
    let title: String
    let author: String
    let coverData: Data?

    var body: some View {
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if let coverData, let image = UIImage(data: coverData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    generated
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
    }

    private var generated: some View {
        let palettes: [[Color]] = [
            [.indigo, .purple], [.teal, .blue], [.orange, .pink],
            [.mint, .teal], [.brown, .orange], [.blue, .indigo], [.pink, .purple]
        ]
        let seed = title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        let colors = palettes[seed % palettes.count]
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "book.closed.fill")
                .font(.system(size: 60))
                .foregroundStyle(.white.opacity(0.15))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(10)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.headline, design: .serif, weight: .bold))
                    .lineLimit(4)
                    .minimumScaleFactor(0.7)
                if !author.isEmpty {
                    Text(author).font(.caption2).opacity(0.85).lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(12)
        }
    }
}
