import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    @State private var reading: Book?
    @State private var toDelete: Book?
    @State private var notesFor: Book?
    private static var autoOpened = false        // при запуске приложения — сразу в книгу, которую читали

    /// Читаемая сейчас книга — первой; дальше недавно открытые, потом новые
    private var ordered: [Book] {
        store.books.sorted { a, b in
            switch (a.lastOpenedAt, b.lastOpenedAt) {
            case let (x?, y?): return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.addedAt > b.addedAt
            }
        }
    }

    private let columns = [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)]
    private var types: [UTType] {
        var t: [UTType] = [.epub, .zip]
        if let fb2 = UTType(filenameExtension: "fb2") { t.append(fb2) }
        return t
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.books.isEmpty {
                    ContentUnavailableView("Здесь появятся ваши книги",
                                           systemImage: "books.vertical",
                                           description: Text("В «Файлах» или мессенджере нажмите на книгу → «Поделиться» → CapeBook. Подходят EPUB, FB2 и FB2.ZIP."))
                        .padding(.top, 80)
                }
                LazyVGrid(columns: columns, spacing: 30) {
                    ForEach(ordered) { book in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { open(book) } label: { CoverView(book: book) }
                                .buttonStyle(.plain)
                            HStack {
                                Text(book.isRead ? "" : (book.progress > 0 ? "\(max(1, Int((book.progress * 100).rounded()))) %" : "НОВАЯ"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Spacer()
                                menu(book)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .navigationTitle("Библиотека")
            .animation(.default, value: ordered.map(\.id))
            .onChange(of: store.continueRequest) { _, _ in
                // с виджета: открыть книгу, которую читали последней (если она ещё не открыта)
                guard reading == nil, let last = ordered.first, last.lastOpenedAt != nil else { return }
                Self.autoOpened = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { reading = last }
            }
            .onAppear {
                guard !Self.autoOpened else { return }
                Self.autoOpened = true
                if let last = ordered.first, last.lastOpenedAt != nil, !last.isRead || last.progress < 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { reading = last }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: types, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { for u in urls { store.importBook(from: u) } }
            }
            .sheet(item: $notesFor) { book in
                NavigationStack { VoiceNotesListView(bookID: book.id) }
                    .presentationDetents([.medium, .large])
            }
            .fullScreenCover(item: $reading) { book in
                ReaderScreen(book: book).ignoresSafeArea()
                    .statusBarHidden(true)
                    .persistentSystemOverlays(.hidden)
            }
            .confirmationDialog("Удалить книгу?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible, presenting: toDelete) { book in
                Button("Удалить «\(book.title)»", role: .destructive) { store.delete(book) }
            } message: { _ in Text("Книга, её закладки и место чтения будут удалены. Цитаты останутся.") }
        }
    }

    private func open(_ book: Book) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        var b = book
        b.lastOpenedAt = Date()
        store.update(b)
        reading = b
    }

    private func menu(_ book: Book) -> some View {
        Menu {
            Button { open(book) } label: { Label("Читать", systemImage: "book") }
            Button {
                store.quotesFilter = book.id
                store.tab = 1
            } label: { Label("Цитаты из книги", systemImage: "quote.opening") }
            if store.voiceNotes.contains(where: { $0.bookID == book.id }) {
                Button { notesFor = book } label: { Label("Голосовые заметки", systemImage: "mic") }
            }
            ShareLink(item: store.fileURL(book)) { Label("Поделиться книгой", systemImage: "square.and.arrow.up") }
            Button {
                var b = book
                b.isRead.toggle()
                b.readAt = b.isRead ? Date() : nil
                store.update(b)
            } label: {
                Label(book.isRead ? "Снять отметку «Прочитано»" : "Отметить прочитанной",
                      systemImage: book.isRead ? "xmark.circle" : "checkmark.circle")
            }
            Button(role: .destructive) { toDelete = book } label: { Label("Удалить из библиотеки", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 32, height: 24)
        }
    }
}
