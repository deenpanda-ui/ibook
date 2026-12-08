import SwiftUI
import SwiftData

/// Тренировка: знакомство с новыми словами и повторение по карточкам.
struct LearningSessionView: View {
    let session: LearningSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(TranslationService.self) private var translator

    @State private var steps: [LearningSession.Step]
    @State private var index = 0
    @State private var flipped = false
    @State private var showIntroTranslation = false
    @State private var contextExpanded = false
    @State private var contextTranslation: String?
    @State private var started = 0
    @State private var skipped = 0
    @State private var known = 0
    @State private var forgotten = 0
    @State private var repeated: Set<UUID> = []

    init(session: LearningSession) {
        self.session = session
        _steps = State(initialValue: session.steps)
    }

    private var current: LearningSession.Step? { steps.indices.contains(index) ? steps[index] : nil }

    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 18) {
                header
                if let step = current {
                    Group {
                        switch step {
                        case .intro(let word): introCard(word)
                        case .review(let word): reviewCard(word)
                        }
                    }
                    .id(step.id + "\(index)")
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                } else {
                    results
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .frame(maxWidth: 620)
        }
        .sensoryFeedback(.selection, trigger: flipped)
    }

    // MARK: Шапка

    private var header: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Закрыть")

            if current != nil {
                ProgressView(value: Double(index), total: Double(max(steps.count, 1)))
                    .tint(.accentColor)
                Text("\(index + 1)/\(steps.count)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Spacer()
            }
        }
        .padding(.top, 8)
    }

    // MARK: Знакомство

    private func introCard(_ word: VocabWord) -> some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 12) {
                    termText(word)
                    Spacer(minLength: 8)
                    Button { Speaker.shared.speak(word.word) } label: {
                        Image(systemName: "speaker.wave.2.fill").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Menu {
                        Button(role: .destructive) { delete(word) } label: {
                            Label("Удалить из словаря", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }

                if showIntroTranslation {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(word.translation).font(.title3.weight(.semibold))
                        if let pos = word.partOfSpeech {
                            Text(pos).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .transition(.opacity)
                } else {
                    Button {
                        withAnimation(.snappy) { showIntroTranslation = true }
                        Task { await loadContextTranslation(word) }
                    } label: {
                        Text("Посмотреть перевод").font(.body.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }

                if !word.context.isEmpty && word.context != word.word {
                    contextBox(word)
                }
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.regularMaterial, in: .rect(cornerRadius: 32))

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button { skip(word) } label: {
                        Text("Пропустить, я это уже знаю")
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Palette.skipBlue)
                    Button { startLearning(word) } label: {
                        Text("Начать учить").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Palette.learnGreen)
                }
                .font(.headline)
                .controlSize(.large)
            }
        }
    }

    @ViewBuilder
    private func termText(_ word: VocabWord) -> some View {
        if word.isPhrase {
            HStack(alignment: .top, spacing: 12) {
                Capsule().fill(.secondary).frame(width: 3)
                Text(word.word)
                    .font(.system(.title, design: .serif).italic())
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(word.word).font(.system(size: 40, weight: .bold, design: .serif))
                if let lemma = word.lemma, lemma != word.word {
                    Text("форма: \(lemma)").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func contextBox(_ word: VocabWord) -> some View {
        Button {
            withAnimation(.snappy) { contextExpanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                if !word.bookTitle.isEmpty {
                    Label(word.bookTitle, systemImage: "book")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ContextText(context: word.context, word: word.isPhrase ? word.word : word.word,
                            font: .system(.callout, design: .serif).italic())
                    .foregroundStyle(.secondary)
                    .lineLimit(contextExpanded ? nil : 3)
                    .multilineTextAlignment(.leading)
                if showIntroTranslation, let translation = word.contextTranslation ?? contextTranslation {
                    Text(translation)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .lineLimit(contextExpanded ? nil : 3)
                }
                Image(systemName: contextExpanded ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    // MARK: Повторение

    private func reviewCard(_ word: VocabWord) -> some View {
        VStack(spacing: 16) {
            ZStack {
                reviewFront(word).opacity(flipped ? 0 : 1)
                reviewBack(word)
                    .opacity(flipped ? 1 : 0)
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 34))
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .onTapGesture { withAnimation(.spring(duration: 0.5)) { flipped.toggle() } }

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    if flipped {
                        Button { answer(word, correct: false) } label: {
                            Label("Не помню", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glass)
                        .tint(.red)
                        Button { answer(word, correct: true) } label: {
                            Label("Помню", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.green)
                    } else {
                        Button { withAnimation(.spring(duration: 0.5)) { flipped = true } } label: {
                            Label("Показать перевод", systemImage: "eye").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
                .font(.headline)
                .controlSize(.large)
            }
        }
    }

    private func reviewFront(_ word: VocabWord) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Text(word.word)
                .font(word.isPhrase ? .system(.title2, design: .serif).italic()
                                    : .system(size: 42, weight: .bold, design: .serif))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            Button { Speaker.shared.speak(word.word) } label: {
                Image(systemName: "speaker.wave.2.fill").frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            if !word.isPhrase && !word.context.isEmpty {
                ContextText(context: word.context, word: word.word)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            Spacer()
            Label("Вспомните перевод и коснитесь карточки", systemImage: "hand.tap")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func reviewBack(_ word: VocabWord) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Text(word.word)
                .font(.system(.title3, design: .serif))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            Text(word.translation)
                .font(.system(size: word.isPhrase ? 24 : 32, weight: .semibold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            if let pos = word.partOfSpeech {
                Text(pos).font(.footnote).foregroundStyle(.secondary)
            }
            if !word.isPhrase, let contextTranslation = word.contextTranslation {
                Text(contextTranslation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            Spacer()
        }
    }

    // MARK: Итоги

    private var results: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "trophy.fill")
                .font(.system(size: 56))
                .foregroundStyle(.yellow)
                .padding(28)
                .glassEffect(.regular, in: .circle)
            Text("Тренировка завершена!")
                .font(.title.weight(.bold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                StatChip(value: "\(started)", title: "Начато новых", systemImage: "sparkles", tint: .blue)
                StatChip(value: "\(skipped)", title: "Уже знаю", systemImage: "forward.fill", tint: .indigo)
                StatChip(value: "\(known)", title: "Помню", systemImage: "checkmark.circle.fill", tint: .green)
                StatChip(value: "\(forgotten)", title: "Повторить", systemImage: "arrow.triangle.2.circlepath", tint: .orange)
            }
            Spacer()
            Button { dismiss() } label: {
                Text("Готово").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
        }
    }

    // MARK: Действия

    private func next() {
        var noAnimation = Transaction()
        noAnimation.disablesAnimations = true
        withTransaction(noAnimation) {
            flipped = false
            showIntroTranslation = false
            contextExpanded = false
            contextTranslation = nil
        }
        withAnimation(.spring(duration: 0.4)) { index += 1 }
    }

    private func skip(_ word: VocabWord) {
        word.markLearned()
        skipped += 1
        next()
    }

    private func startLearning(_ word: VocabWord) {
        word.startLearning()
        started += 1
        steps.append(.review(word))   // сразу закрепим в этой же тренировке
        next()
    }

    private func answer(_ word: VocabWord, correct: Bool) {
        word.registerAnswer(correct: correct)
        if correct {
            known += 1
        } else {
            forgotten += 1
            if !repeated.contains(word.id) {
                repeated.insert(word.id)
                steps.append(.review(word))
            }
        }
        next()
    }

    private func delete(_ word: VocabWord) {
        steps.removeAll { $0.word.id == word.id && $0.id != current?.id }
        next()
        modelContext.delete(word)
    }

    private func loadContextTranslation(_ word: VocabWord) async {
        guard word.contextTranslation == nil, !word.context.isEmpty, word.context != word.word else { return }
        if let result = try? await translator.translate(word.context) {
            contextTranslation = result
            word.contextTranslation = result
        }
    }
}
