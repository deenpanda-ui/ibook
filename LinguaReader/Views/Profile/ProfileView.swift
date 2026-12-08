import SwiftUI
import SwiftData

/// «Профиль»: статистика, настройки чтения и обучения, поддержка.
struct ProfileView: View {
    @Query private var books: [Book]
    @Query private var words: [VocabWord]
    @Query private var favorites: [FavoriteItem]

    @AppStorage(LearnPrefs.newPerSession) private var newPerSession = 10
    @AppStorage(LearnPrefs.introSeen) private var learnIntroSeen = false
    @AppStorage("reader.gestureHintSeen") private var gestureHintSeen = false

    @State private var showReaderSettings = false
    @State private var showGestures = false
    @State private var bugReport: BugReportRequest?
    @Environment(AIService.self) private var ai

    private var finishedBooks: Int { books.filter { $0.progress >= 0.98 }.count }
    private var learnedCount: Int { words.filter { $0.status == .learned }.count }
    private var reviewsCount: Int { words.reduce(0) { $0 + $1.reviewCount } }

    private var aiStatus: String {
        switch ai.state {
        case .notDownloaded: ai.wasDownloaded ? "скачана" : "не скачана"
        case .downloading(let f): "\(Int(f * 100))%"
        case .loading: "загрузка…"
        case .ready: "готова"
        case .failed: "ошибка"
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        Image(systemName: "book.pages.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(
                                LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 16)
                            )
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Montara").font(.title2.weight(.bold))
                            Text("Читайте и учите английский").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section("Статистика") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        StatChip(value: "\(books.count)", title: "Книг", systemImage: "books.vertical.fill", tint: .indigo)
                        StatChip(value: "\(finishedBooks)", title: "Прочитано", systemImage: "checkmark.circle.fill", tint: .green)
                        StatChip(value: "\(words.count)", title: "В словаре", systemImage: "character.book.closed.fill", tint: .orange)
                        StatChip(value: "\(learnedCount)", title: "Выучено", systemImage: "checkmark.seal.fill", tint: .teal)
                        StatChip(value: "\(reviewsCount)", title: "Повторений", systemImage: "arrow.triangle.2.circlepath", tint: .blue)
                        StatChip(value: "\(favorites.count)", title: "В избранном", systemImage: "star.fill", tint: .pink)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section("Чтение") {
                    Button { showReaderSettings = true } label: {
                        Label("Оформление текста", systemImage: "textformat.size")
                    }
                    Button { showGestures = true } label: {
                        Label("Жесты в режиме чтения", systemImage: "hand.tap")
                    }
                    Toggle(isOn: Binding(get: { !gestureHintSeen }, set: { gestureHintSeen = !$0 })) {
                        Label("Подсказка при открытии книги", systemImage: "lightbulb")
                    }
                }

                Section {
                    HStack {
                        Label("Модель \(AIService.modelName)", systemImage: "sparkles")
                        Spacer()
                        Text(aiStatus).foregroundStyle(.secondary)
                    }
                    if case .downloading(let fraction) = ai.state {
                        ProgressView(value: fraction)
                    }
                    if !ai.isReady {
                        Button {
                            ai.prepare()
                        } label: {
                            Label(ai.wasDownloaded ? "Загрузить модель" : "Скачать модель (\(AIService.sizeText))",
                                  systemImage: "arrow.down.circle")
                        }
                        .disabled(ai.state == .loading || { if case .downloading = ai.state { return true }; return false }())
                    } else {
                        Button { ai.unload() } label: {
                            Label("Выгрузить из памяти", systemImage: "memorychip")
                        }
                    }
                } header: {
                    Text("Умный перевод (ИИ)")
                } footer: {
                    Text("Кнопка «Объяснить» в пузыре перевода: перевод по контексту, другие значения, грамматика, идиомы. Работает на iPhone без интернета. Нужен iPhone 15 Pro или новее.")
                }

                Section("Обучение") {
                    Stepper(value: $newPerSession, in: 3...30) {
                        Label("Новых за тренировку: \(newPerSession)", systemImage: "sparkles")
                    }
                    Button { learnIntroSeen = false } label: {
                        Label("Показать вводный экран", systemImage: "info.circle")
                    }
                }

                Section("Поддержка") {
                    Button { bugReport = BugReportRequest() } label: {
                        Label("Сообщить об ошибке", systemImage: "ladybug")
                    }
                    LabeledContent("Версия", value: appVersion)
                }
            }
            .scrollContentBackground(.hidden)
            .background { AmbientBackground() }
            .navigationTitle("Профиль")
            .sheet(isPresented: $showReaderSettings) {
                ReaderSettingsView()
            }
            .sheet(isPresented: $showGestures) {
                GestureHintView(showsDontShowAgain: false) { _ in showGestures = false }
                    .presentationDetents([.medium, .large])
                    .presentationBackground(.clear)
            }
            .sheet(item: $bugReport) { request in
                BugReportView(prefilled: request.prefilled)
            }
        }
    }
}
