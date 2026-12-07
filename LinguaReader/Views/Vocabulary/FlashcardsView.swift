import SwiftUI

/// Тренировка карточками: слово → перевод, «Помню / Не помню».
struct FlashcardsView: View {
    let session: TrainingSession

    @Environment(\.dismiss) private var dismiss
    @State private var queue: [VocabWord]
    @State private var index = 0
    @State private var flipped = false
    @State private var known = 0
    @State private var forgotten = 0
    @State private var repeated: Set<UUID> = []

    init(session: TrainingSession) {
        self.session = session
        _queue = State(initialValue: session.words)
    }

    private var current: VocabWord? { queue.indices.contains(index) ? queue[index] : nil }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()
                VStack(spacing: 24) {
                    ProgressView(value: Double(min(index, queue.count)), total: Double(max(queue.count, 1)))
                        .tint(.accentColor)
                    if let word = current {
                        card(for: word)
                            .id(word.id)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                    removal: .move(edge: .leading).combined(with: .opacity)))
                        Spacer(minLength: 0)
                        controls
                    } else {
                        results
                    }
                }
                .padding(20)
                .frame(maxWidth: 600)
            }
            .navigationTitle(current == nil ? "" : "\(index + 1) из \(queue.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Закрыть")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: flipped)
    }

    // MARK: Card

    private func card(for word: VocabWord) -> some View {
        ZStack {
            front(word).opacity(flipped ? 0 : 1)
            back(word)
                .opacity(flipped ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 360, maxHeight: 460)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 36))
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        .onTapGesture {
            withAnimation(.spring(duration: 0.5)) { flipped.toggle() }
        }
    }

    private func front(_ word: VocabWord) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Text(word.word)
                .font(.system(size: 42, weight: .bold, design: .serif))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            if let pos = word.partOfSpeech { GlassTag(text: pos) }
            Button { Speaker.shared.speak(word.word) } label: {
                Image(systemName: "speaker.wave.2.fill").frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            if !word.context.isEmpty {
                ContextText(context: word.context, word: word.word)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            Spacer()
            Label("Нажмите, чтобы увидеть перевод", systemImage: "hand.tap")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func back(_ word: VocabWord) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Text(word.word)
                .font(.system(.title3, design: .serif))
                .foregroundStyle(.secondary)
            Text(word.translation)
                .font(.system(size: 32, weight: .semibold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            if let lemma = word.lemma, lemma != word.word {
                Text("начальная форма: \(lemma)").font(.footnote).foregroundStyle(.secondary)
            }
            if let contextTranslation = word.contextTranslation {
                Text(contextTranslation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            Spacer()
        }
    }

    // MARK: Controls

    private var controls: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                if flipped {
                    Button { answer(false) } label: {
                        Label("Не помню", systemImage: "xmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.red)
                    Button { answer(true) } label: {
                        Label("Помню", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.green)
                } else {
                    Button {
                        withAnimation(.spring(duration: 0.5)) { flipped = true }
                    } label: {
                        Label("Показать перевод", systemImage: "eye").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                }
            }
            .font(.headline)
            .controlSize(.extraLarge)
        }
    }

    private func answer(_ correct: Bool) {
        guard let word = current else { return }
        word.registerAnswer(correct: correct)
        if correct {
            known += 1
        } else {
            forgotten += 1
            if !repeated.contains(word.id) {
                repeated.insert(word.id)
                queue.append(word)   // покажем ещё раз в конце тренировки
            }
        }
        var noAnimation = Transaction()
        noAnimation.disablesAnimations = true
        withTransaction(noAnimation) { flipped = false }
        withAnimation(.spring(duration: 0.4)) { index += 1 }
    }

    // MARK: Results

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
            HStack(spacing: 12) {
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
}
