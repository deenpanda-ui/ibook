import Foundation
import SwiftData

enum FavoriteKind: String, CaseIterable, Identifiable, Codable {
    case word, sentence
    var id: String { rawValue }
}

/// Избранное: слова и предложения с переводом.
@Model
final class FavoriteItem {
    var id: UUID = UUID()
    var kindRaw: String = FavoriteKind.word.rawValue
    var text: String = ""
    var translation: String = ""
    var context: String = ""
    var bookTitle: String = ""
    var addedAt: Date = Date.now

    init(kind: FavoriteKind, text: String, translation: String, context: String, bookTitle: String) {
        self.kindRaw = kind.rawValue
        self.text = text
        self.translation = translation
        self.context = context
        self.bookTitle = bookTitle
    }

    var kind: FavoriteKind {
        get { FavoriteKind(rawValue: kindRaw) ?? .word }
        set { kindRaw = newValue.rawValue }
    }
}
