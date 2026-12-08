import SwiftUI
import SwiftData
import Translation

@main
struct LinguaReaderApp: App {
    @State private var translator = TranslationService()
    @State private var router = AppRouter()
    @State private var ai = AIService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(translator)
                .environment(router)
                .environment(ai)
        }
        .modelContainer(for: [Book.self, VocabWord.self, FavoriteItem.self])
    }
}

enum AppTab: Hashable {
    case library, learn, dictionary, favorites, profile
}

/// Общее состояние навигации: какую книгу открыть после «Открыть в Montara».
@MainActor
@Observable
final class AppRouter {
    var bookToOpen: Book?
    var isImporting = false
    var importError: String?
}

/// Корневой экран: три раздела в «стеклянном» таб-баре iOS 26/27.
struct RootView: View {
    @Environment(TranslationService.self) private var translator
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Query private var vocabulary: [VocabWord]
    @Query private var books: [Book]
    @State private var tab: AppTab = .library

    private var dueCount: Int {
        vocabulary.filter(\.isDue).count
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Библиотека", systemImage: "books.vertical.fill", value: AppTab.library) {
                LibraryView()
            }
            Tab("Учить", systemImage: "graduationcap.fill", value: AppTab.learn) {
                LearnView()
            }
            .badge(dueCount)
            Tab("Словарь", systemImage: "character.book.closed.fill", value: AppTab.dictionary) {
                VocabularyView()
            }
            Tab("Избранное", systemImage: "star.fill", value: AppTab.favorites) {
                FavoritesView()
            }
            Tab("Профиль", systemImage: "person.crop.circle.fill", value: AppTab.profile) {
                ProfileView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Системный офлайн-переводчик Apple (англ. → рус.). Сессия живёт, пока открыт корневой экран.
        .translationTask(translator.configuration) { session in
            await translator.run(session: session)
        }
        // Файл открыт из «Файлов», почты, Telegram и т.д. через «Поделиться → Montara».
        .onOpenURL { url in
            Task { await openExternalFile(url) }
        }
        .overlay {
            if router.isImporting {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("Открываю книгу…").font(.callout.weight(.medium))
                }
                .padding(28)
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
            }
        }
        .alert("Не удалось открыть книгу",
               isPresented: Binding(get: { router.importError != nil },
                                    set: { if !$0 { router.importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(router.importError ?? "")
        }
    }

    private func openExternalFile(_ url: URL) async {
        tab = .library
        router.isImporting = true
        defer { router.isImporting = false }

        let access = url.startAccessingSecurityScopedResource()
        defer {
            if access { url.stopAccessingSecurityScopedResource() }
            // Копию из папки Inbox больше не храним — книга уже в базе.
            if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        }

        do {
            let data = try Data(contentsOf: url)
            let (parsed, contentData) = try await BookParser.makeBook(from: data, fileName: url.lastPathComponent)

            // Та же книга уже есть — просто открываем её.
            if let existing = books.first(where: { $0.title == parsed.title && $0.author == parsed.author }) {
                router.bookToOpen = existing
                return
            }
            let book = Book(parsed: parsed, contentData: contentData)
            modelContext.insert(book)
            router.bookToOpen = book
        } catch {
            router.importError = "«\(url.lastPathComponent)»: \(error.localizedDescription)"
            ErrorLog.record(error.localizedDescription, context: "Открытие \(url.lastPathComponent)")
        }
    }
}
