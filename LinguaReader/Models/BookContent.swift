import Foundation

/// Текст книги, разобранный из FB2/EPUB. Хранится в Book.contentData как JSON.
struct BookContent: Codable, Sendable {
    var chapters: [Chapter]
}

struct Chapter: Codable, Sendable, Identifiable {
    var id: UUID = UUID()
    var title: String
    var blocks: [TextBlock]
}

struct TextBlock: Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case heading, subtitle, paragraph, poem, epigraph, author, empty
    }
    var kind: Kind
    var text: String
}

/// Результат разбора файла книги.
struct ParsedBook: Sendable {
    var title: String
    var author: String
    var language: String
    var format: String
    var coverData: Data?
    var content: BookContent

    var wordCount: Int {
        content.chapters.reduce(0) { total, chapter in
            total + chapter.blocks.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        }
    }
}
