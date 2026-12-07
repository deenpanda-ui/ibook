import Foundation

/// Разбор EPUB 2/3: container.xml → OPF (метаданные, manifest, spine) → XHTML-главы.
enum EPUBParser {

    static func parse(zip: ZipArchive, fallbackTitle: String) throws -> ParsedBook {
        let containerData = try zip.extract("META-INF/container.xml")
        let container = String(decoding: containerData, as: UTF8.self)
        guard let opfPath = firstMatch(#"full-path\s*=\s*["']([^"']+)["']"#, in: container) else {
            throw BookImportError.invalidFile("Не найден OPF-файл EPUB.")
        }

        let opf = OPFParser()
        let parser = XMLParser(data: try zip.extract(opfPath))
        parser.delegate = opf
        parser.shouldResolveExternalEntities = false
        parser.parse()

        let baseDirectory = (opfPath as NSString).deletingLastPathComponent

        var chapters: [Chapter] = []
        var pendingHeadings: [TextBlock] = []   // титульные страницы частей без текста
        var pendingTitle: String?

        for idref in opf.spine {
            guard let item = opf.manifest[idref],
                  item.mediaType.contains("html") || item.href.lowercased().hasSuffix("htm") || item.href.lowercased().hasSuffix("html")
            else { continue }
            let path = resolve(item.href, relativeTo: baseDirectory)
            guard let data = try? zip.extract(path) else { continue }

            let html = decodeText(data)
            let extracted = HTMLTextExtractor.extract(html)
            let hasBodyText = extracted.blocks.contains { block in
                block.kind != .heading && block.kind != .empty && block.text.rangeOfCharacter(from: .letters) != nil
            }

            if !hasBodyText {
                // Обложка/страница части: заголовки переносим в следующую главу.
                let headings = extracted.blocks.filter { $0.kind == .heading || $0.kind == .subtitle }
                pendingHeadings.append(contentsOf: headings)
                if pendingTitle == nil { pendingTitle = extracted.title }
                continue
            }

            var blocks = pendingHeadings + extracted.blocks
            while blocks.first?.kind == .empty { blocks.removeFirst() }
            while blocks.last?.kind == .empty { blocks.removeLast() }
            let title = extracted.title ?? pendingTitle ?? "Глава \(chapters.count + 1)"
            chapters.append(Chapter(title: title, blocks: blocks))
            pendingHeadings = []
            pendingTitle = nil
        }

        guard !chapters.isEmpty else { throw BookImportError.noText }

        // Обложка: EPUB 3 (properties="cover-image") или EPUB 2 (<meta name="cover">).
        var coverData: Data?
        let coverItem = opf.manifest.values.first { $0.properties.contains("cover-image") }
            ?? opf.coverID.flatMap { opf.manifest[$0] }
            ?? opf.manifest.values.first { $0.mediaType.hasPrefix("image") && $0.id.lowercased().contains("cover") }
        if let coverItem, coverItem.mediaType.hasPrefix("image") {
            coverData = try? zip.extract(resolve(coverItem.href, relativeTo: baseDirectory))
        }

        return ParsedBook(
            title: opf.title.isEmpty ? fallbackTitle : opf.title,
            author: opf.creators.joined(separator: ", "),
            language: opf.language.isEmpty ? "en" : opf.language,
            format: "EPUB",
            coverData: coverData,
            content: BookContent(chapters: chapters)
        )
    }

    // MARK: - Helpers

    static func resolve(_ href: String, relativeTo base: String) -> String {
        var cleanHref = href
        if let hash = cleanHref.firstIndex(of: "#") { cleanHref = String(cleanHref[..<hash]) }
        cleanHref = cleanHref.removingPercentEncoding ?? cleanHref

        var components = base.isEmpty ? [] : base.split(separator: "/").map(String.init)
        for part in cleanHref.split(separator: "/").map(String.init) {
            switch part {
            case ".", "": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(part)
            }
        }
        return components.joined(separator: "/")
    }

    static func decodeText(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

/// Чтение OPF-пакета EPUB.
private final class OPFParser: NSObject, XMLParserDelegate {
    struct Item { let id: String; let href: String; let mediaType: String; let properties: String }

    var title = ""
    var creators: [String] = []
    var language = ""
    var coverID: String?
    var manifest: [String: Item] = [:]
    var spine: [String] = []

    private var current = ""
    private var buffer = ""

    private func local(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        current = local(elementName)
        buffer = ""
        switch current {
        case "item":
            if let id = attributes["id"], let href = attributes["href"] {
                manifest[id] = Item(id: id, href: href,
                                    mediaType: attributes["media-type"] ?? "",
                                    properties: attributes["properties"] ?? "")
            }
        case "itemref":
            if let idref = attributes["idref"], attributes["linear"] != "no" { spine.append(idref) }
        case "meta":
            if attributes["name"] == "cover", let content = attributes["content"] { coverID = content }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { buffer += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let value = buffer.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        switch local(elementName) {
        case "title": if title.isEmpty { title = value }
        case "creator": if !value.isEmpty { creators.append(value) }
        case "language": if language.isEmpty { language = value }
        default: break
        }
        buffer = ""
    }
}
