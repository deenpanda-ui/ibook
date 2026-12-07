import SwiftUI
import SwiftData

enum LearnPrefs {
    static let introSeen = "learn.introSeen"
    static let newPerSession = "learn.newPerSession"
}

struct LearningSession: Identifiable {
    enum Step: Identifiable {
        case intro(VocabWord)
        case review(VocabWord)

        var id: String {
            switch self {
            case .intro(let w): "intro-\(w.id)"
            case .review(let w): "review-\(w.id)"
            }
        }
        var word: VocabWord {
            switch self {
            case .intro(let w), .review(let w): w
            }
        }
    }

    let id = UUID()
    let steps: [Step]
}

/// Вкладка «Учить»: интервальное повторение.
struct LearnView: View {
    @Query(sort: \VocabWord.addedAt) private var items: [VocabWord]
    @AppStorage(LearnPrefs.introSeen) private var introSeen = false
    @AppStorage(LearnPrefs.newPerSession) private var newPerSession = 10
    @State private var session: LearningSession?

    private var newItems: [VocabWord] { items.filter { $0.status == .new } }
    private var dueItems: [VocabWord] { items.filter(\.isDue) }
    private var learningCount: Int { items.filter { $0.status == .learning }.count }
    private var learnedCount: Int { items.filter { $0.status == .learned }.count }

    private var nextReview: Date? {
        items.filter { $0.startedAt != nil && !$0.isDue }.map(\.nextReview).min()
    }

    var body: some View {
        NavigationStack {
            Group {
                if introSeen {
                    dashboard
                } else {
                    welcome
                }
            }
            .background { AmbientBackground() }
            .fullScreenCover(item: $session) { session in
                LearningSessionView(session: session)
            }
        }
    }

    // MARK: Приветствие

    private var welcome: some View {
        VStack(spacing: 26) {
            Spacer()
            ZStack {
                Circle().fill(.tint.opacity(0.12)).frame(width: 220, height: 220)
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 92, weight: .light))
                    .foregroundStyle(.tint)
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(14)
                    .glassEffect(.regular, in: .circle)
                    .offset(x: 82, y: -70)
                Image(systemName: "checkmark")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.green)
                    .padding(14)
                    .glassEffect(.regular, in: .circle)
                    .offset(x: -86, y: 64)
            }
            VStack(spacing: 12) {
                Text("Добро пожаловать в")
                    .font(.title3)
                Text("Интервальное повторение")
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Научно доказанная методика: слова повторяются с растущими интервалами — через день, три, неделю, две и месяц. Так они переходят в долговременную память.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            Spacer()
            Button {
                withAnimation(.spring) { introSeen = true }
            } label: {
                Text("Начать учить").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: 560)
    }

    // MARK: Главный экран

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                todayCard

                HStack(spacing: 12) {
                    StatChip(value: "\(newItems.count)", title: "Новые", systemImage: "sparkles", tint: .blue)
                    StatChip(value: "\(learningCount)", title: "Изучаю", systemImage: "arrow.triangle.2.circlepath", tint: .orange)
                    StatChip(value: "\(learnedCount)", title: "Выучено", systemImage: "checkmark.seal.fill", tint: .green)
                }

                howItWorks
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Учить")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation { introSeen = false } } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel("О методике")
            }
        }
    }

    private var todayCard: some View {
        let newCount = min(newItems.count, newPerSession)
        let reviewCount = min(dueItems.count, 30)
        return VStack(alignment: .leading, spacing: 16) {
            Text("Сегодня")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if items.isEmpty {
                Text("Пока нечего учить")
                    .font(.title2.weight(.bold))
                Text("Во время чтения дважды коснитесь слова или один раз — предложения, затем нажмите ＋.")
                    .foregroundStyle(.secondary)
            } else if newCount + reviewCount == 0 {
                Text("Всё повторено 🎉")
                    .font(.title2.weight(.bold))
                if let nextReview {
                    Text("Следующее повторение \(nextReview.formatted(.relative(presentation: .named))).")
                        .foregroundStyle(.secondary)
                }
                Button { startPractice() } label: {
                    Label("Повторить всё равно", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else {
                HStack(spacing: 20) {
                    countView(reviewCount, "на повторение", .orange)
                    countView(newCount, newCount == 1 ? "новое" : "новых", .blue)
                }
                Button { startSession() } label: {
                    Text("Начать").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    private func countView(_ value: Int, _ title: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(color)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Как это работает").font(.headline)
            step("1", "Знакомство", "Новое слово показывается в контексте из книги. Знаете его — пропустите.")
            step("2", "Повторение", "Вспомните перевод и честно ответьте: помню или нет.")
            step("3", "Интервалы", "Чем лучше помните, тем реже слово будет попадаться: 1 → 3 → 7 → 14 → 30 дней.")
        }
        .padding(18)
        .background(.thinMaterial, in: .rect(cornerRadius: 24))
    }

    private func step(_ number: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.subheadline.weight(.bold))
                .frame(width: 28, height: 28)
                .glassEffect(.regular.tint(.accentColor.opacity(0.3)), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func startSession() {
        let intros = newItems.prefix(newPerSession).map { LearningSession.Step.intro($0) }
        let reviews = dueItems.shuffled().prefix(30).map { LearningSession.Step.review($0) }
        let steps = Array(intros) + Array(reviews)
        guard !steps.isEmpty else { return }
        session = LearningSession(steps: steps)
    }

    private func startPractice() {
        let started = items.filter { $0.startedAt != nil }
        let steps = started.shuffled().prefix(20).map { LearningSession.Step.review($0) }
        guard !steps.isEmpty else { return }
        session = LearningSession(steps: Array(steps))
    }
}
