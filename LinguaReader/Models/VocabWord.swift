import Foundation
import SwiftData
import SwiftUI

/// Слово в разделе «Учить слова». Повторение по системе Лейтнера (коробки 0…5).
@Model
final class VocabWord {
    var id: UUID = UUID()
    var word: String = ""
    var translation: String = ""
    var lemma: String?
    var partOfSpeech: String?
    var context: String = ""
    var contextTranslation: String?
    var bookTitle: String = ""
    var addedAt: Date = Date.now
    var box: Int = 0
    var nextReview: Date = Date.now
    var reviewCount: Int = 0
    var correctCount: Int = 0
    /// "word" — слово, "phrase" — предложение/фраза.
    var kindRaw: String = "word"
    /// Когда пользователь нажал «Начать учить». nil — ещё не начато.
    var startedAt: Date?

    init(word: String, translation: String, lemma: String?, partOfSpeech: String?,
         context: String, contextTranslation: String?, bookTitle: String, isPhrase: Bool = false) {
        self.kindRaw = isPhrase ? "phrase" : "word"
        self.word = word
        self.translation = translation
        self.lemma = lemma
        self.partOfSpeech = partOfSpeech
        self.context = context
        self.contextTranslation = contextTranslation
        self.bookTitle = bookTitle
    }
}

enum LearningStatus: String, CaseIterable, Identifiable {
    case new, learning, learned
    var id: String { rawValue }

    var title: String {
        switch self {
        case .new: "Новое"
        case .learning: "Изучаю"
        case .learned: "Выучено"
        }
    }

    var color: Color {
        switch self {
        case .new: .blue
        case .learning: .orange
        case .learned: .green
        }
    }
}

extension VocabWord {
    static let maxBox = 5

    var isPhrase: Bool { kindRaw == "phrase" }

    var status: LearningStatus {
        if box >= Self.maxBox { return .learned }
        if startedAt == nil && box == 0 { return .new }
        return .learning
    }

    /// Пора повторить (только для начатых слов).
    var isDue: Bool { startedAt != nil && nextReview <= .now }

    func startLearning() {
        startedAt = .now
        box = 0
        nextReview = .now
    }

    /// Интервал до следующего повторения для коробки (дни: 0, 1, 3, 7, 14, 30).
    static func interval(for box: Int) -> TimeInterval {
        let days: [Double] = [0, 1, 3, 7, 14, 30]
        return days[min(max(box, 0), days.count - 1)] * 86_400
    }

    func registerAnswer(correct: Bool) {
        if startedAt == nil { startedAt = .now }
        reviewCount += 1
        if correct {
            correctCount += 1
            box = min(box + 1, Self.maxBox)
        } else {
            box = min(box, 1)
        }
        nextReview = Date.now.addingTimeInterval(Self.interval(for: correct ? box : 0))
    }

    func markLearned() {
        if startedAt == nil { startedAt = .now }
        box = Self.maxBox
        nextReview = Date.now.addingTimeInterval(Self.interval(for: box))
    }

    func resetProgress() {
        startedAt = nil
        box = 0
        reviewCount = 0
        correctCount = 0
        nextReview = .now
    }
}
