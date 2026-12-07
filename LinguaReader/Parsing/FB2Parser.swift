import Foundation

enum BookImportError: LocalizedError {
    case invalidFile(String)
    case noText
    case unsupported

    var errorDescription: String? {
        switch self {
        case .invalidFile(let details):
            "Файл повреждён или имеет неверный формат. \(details)"
        case .noText:
            "В книге не найден текст."
        case .unsupported:
            "Поддерживаются книги в форматах FB2, FB2.ZIP и EPUB."
        }
    }
}

/// Разбор FictionBook 2 (FB2) через XMLParser.
/// Кодировку (UTF-8, windows-1251 и т.д.) XMLParser определяет по XML-декларации.
final class FB2Parser: NSObject, XMLParserDelegate {

    static func parse(data: Data, fallbackTitle: String) throws -> ParsedBook {
        let handler = FB2Parser()
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        handler.finishChapter()

        if !ok && handler.chapters.isEmpty {
            throw BookImportError.invalidFile(parser.parserError?.localizedDescription ?? "")
        }
        guard !handler.chapters.isEmpty else { throw BookImportError.noText }

        let title = handler.bookTitle.isEmpty ? fallbackTitle : handler.bookTitle
        return ParsedBook(
            title: title,
            author: handler.authors.joined(separator: ", "),
            language: handler.language.isEmpty ? "en" : handler.language,
            format: "FB2",
            coverData: handler.coverData,
            content: BookContent(chapters: handler.chapters)
        )
    }

    // MARK: - State

    private var stack: [String] = []
    private var buffer = ""
    private var isCollectingText = false
    private var skippingNoteRef = false

    private var bookTitle = ""
    private var authors: [String] = []
    private var firstName = "", middleName = "", lastName = ""
    private var language = ""

    private var coverID: String?
    private var collectingCover = false
    private var binaryBuffer = ""
    private var coverData: Data?

    private var inSkippedBody = false
    private var chapters: [Chapter] = []
    private var current: Chapter?
    private var titleLines: [String] = []

    private var isInMainBody: Bool { has("body") && !inSkippedBody }

    private func has(_ element: String) -> Bool { stack.contains(element) }

    private func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }

    private func normalize(_ string: String) -> String {
        string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Chapters

    private func ensureChapter() {
        if current == nil { current = Chapter(title: "", blocks: []) }
    }

    private func append(_ kind: TextBlock.Kind, _ text: String) {
        ensureChapter()
        current?.blocks.append(TextBlock(kind: kind, text: text))
    }

    fileprivate func finishChapter() {
        guard var chapter = current else { return }
        current = nil
        while chapter.blocks.last?.kind == .empty { chapter.blocks.removeLast() }
        while chapter.blocks.first?.kind == .empty { chapter.blocks.removeFirst() }
        guard chapter.blocks.contains(where: { $0.kind != .empty }) else { return }
        if chapter.title.isEmpty { chapter.title = "Глава \(chapters.count + 1)" }
        chapters.append(chapter)
    }

    // MARK: - XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = localName(elementName)
        stack.append(name)

        switch name {
        case "body":
            let bodyName = attributeDict["name"]?.lowercased() ?? ""
            inSkippedBody = ["notes", "comments", "footnotes"].contains(bodyName)
        case "section":
            // Новая глава начинается, если в текущей уже есть текст (а не только заголовки).
            if isInMainBody, let chapter = current,
               chapter.blocks.contains(where: { $0.kind != .heading && $0.kind != .empty }) {
                finishChapter()
            }
        case "title":
            if isInMainBody { titleLines = [] }
        case "p", "v", "subtitle", "text-author":
            buffer = ""
            isCollectingText = true
        case "empty-line":
            if isInMainBody { append(.empty, "") }
        case "a":
            if attributeDict["type"] == "note" { skippingNoteRef = true }
        case "image":
            if has("coverpage"), coverID == nil,
               let href = attributeDict.first(where: { $0.key.hasSuffix("href") })?.value {
                coverID = href.hasPrefix("#") ? String(href.dropFirst()) : href
            }
        case "binary":
            if let id = attributeDict["id"], id == coverID {
                collectingCover = true
                binaryBuffer = ""
            }
        case "author":
            if has("title-info") { firstName = ""; middleName = ""; lastName = "" }
        case "book-title", "lang":
            if has("title-info") { buffer = ""; isCollectingText = true }
        case "first-name", "middle-name", "last-name":
            if has("title-info") && has("author") { buffer = ""; isCollectingText = true }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if collectingCover { binaryBuffer += string; return }
        if isCollectingText && !skippingNoteRef { buffer += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if isCollectingText, let string = String(data: CDATABlock, encoding: .utf8) { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let name = localName(elementName)
        defer { if !stack.isEmpty { stack.removeLast() } }

        switch name {
        case "p", "v", "subtitle", "text-author":
            isCollectingText = false
            let text = normalize(buffer)
            guard isInMainBody, !text.isEmpty else { break }
            if has("title") {
                titleLines.append(text)
                append(.heading, text)
            } else if name == "v" {
                append(.poem, text)
            } else if name == "subtitle" {
                append(.subtitle, text)
            } else if name == "text-author" {
                append(.author, text)
            } else if has("epigraph") {
                append(.epigraph, text)
            } else if has("cite") {
                append(.poem, text)
            } else {
                append(.paragraph, text)
            }
        case "title":
            if isInMainBody, !titleLines.isEmpty {
                ensureChapter()
                current?.title = titleLines.joined(separator: ". ")
            }
        case "a":
            skippingNoteRef = false
        case "book-title":
            if has("title-info") { bookTitle = normalize(buffer); isCollectingText = false }
        case "lang":
            if has("title-info") { language = normalize(buffer); isCollectingText = false }
        case "first-name":
            if has("title-info") && has("author") { firstName = normalize(buffer); isCollectingText = false }
        case "middle-name":
            if has("title-info") && has("author") { middleName = normalize(buffer); isCollectingText = false }
        case "last-name":
            if has("title-info") && has("author") { lastName = normalize(buffer); isCollectingText = false }
        case "author":
            if has("title-info") {
                let full = [firstName, middleName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
                if !full.isEmpty { authors.append(full) }
            }
        case "binary":
            if collectingCover {
                coverData = Data(base64Encoded: binaryBuffer, options: .ignoreUnknownCharacters)
                collectingCover = false
                binaryBuffer = ""
            }
        case "body":
            if isInMainBody { finishChapter() }
            inSkippedBody = false
        default:
            break
        }
    }
}
