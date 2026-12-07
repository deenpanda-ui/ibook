import Foundation
import SwiftData

@Model
final class Book {
    var id: UUID = UUID()
    var title: String = ""
    var author: String = ""
    var language: String = "en"
    var format: String = "FB2"
    var addedAt: Date = Date.now
    var lastOpenedAt: Date?
    @Attribute(.externalStorage) var coverData: Data?
    @Attribute(.externalStorage) var contentData: Data = Data()
    var chapterTitles: [String] = []
    var chapterCount: Int = 0
    var wordCount: Int = 0
    /// Текущая глава и позиция внутри неё (0…1).
    var currentChapter: Int = 0
    var chapterProgress: Double = 0

    init(parsed: ParsedBook, contentData: Data) {
        self.title = parsed.title
        self.author = parsed.author
        self.language = parsed.language
        self.format = parsed.format
        self.coverData = parsed.coverData
        self.contentData = contentData
        self.chapterTitles = parsed.content.chapters.map(\.title)
        self.chapterCount = parsed.content.chapters.count
        self.wordCount = parsed.wordCount
    }

    /// Общий прогресс чтения книги 0…1.
    var progress: Double {
        guard chapterCount > 0 else { return 0 }
        return min(1, (Double(currentChapter) + chapterProgress) / Double(chapterCount))
    }
}
