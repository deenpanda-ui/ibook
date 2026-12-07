import SwiftUI
import SwiftData
import Translation

@main
struct LinguaReaderApp: App {
    @State private var translator = TranslationService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(translator)
        }
        .modelContainer(for: [Book.self, VocabWord.self, FavoriteItem.self])
    }
}

/// Корневой экран: три раздела в «стеклянном» таб-баре iOS 26/27.
struct RootView: View {
    @Environment(TranslationService.self) private var translator
    @Query private var vocabulary: [VocabWord]

    private var dueCount: Int {
        let now = Date.now
        return vocabulary.filter { $0.nextReview <= now }.count
    }

    var body: some View {
        TabView {
            Tab("Библиотека", systemImage: "books.vertical.fill") {
                LibraryView()
            }
            Tab("Учить слова", systemImage: "graduationcap.fill") {
                VocabularyView()
            }
            .badge(dueCount)
            Tab("Избранное", systemImage: "star.fill") {
                FavoritesView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Системный офлайн-переводчик Apple (англ. → рус.). Сессия живёт, пока открыт корневой экран.
        .translationTask(translator.configuration) { session in
            await translator.run(session: session)
        }
    }
}
