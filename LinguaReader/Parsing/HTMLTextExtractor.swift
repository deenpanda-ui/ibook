import Foundation

/// Терпимый к ошибкам конвертер XHTML/HTML → блоки текста для режима чтения.
/// Не использует XMLParser, т.к. в EPUB часто встречаются HTML-сущности (&nbsp; и т.п.).
enum HTMLTextExtractor {

    struct Result {
        var title: String?
        var blocks: [TextBlock]
    }

    private static let skipTags: Set<String> = ["head", "script", "style", "svg", "math", "nav"]
    private static let blockTags: Set<String> = [
        "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "section", "article",
        "tr", "dd", "dt", "figcaption", "pre", "aside", "header", "footer", "body", "td"
    ]

    static func extract(_ html: String) -> Result {
        var blocks: [TextBlock] = []
        var buffer = ""
        var openBlocks: [String] = []
        var skipDepth = 0

        func currentKind() -> TextBlock.Kind {
            for tag in openBlocks.reversed() {
                switch tag {
                case "h1", "h2", "h3": return .heading
                case "h4", "h5", "h6": return .subtitle
                case "blockquote": return .poem
                default: continue
                }
            }
            return .paragraph
        }

        func flush() {
            let text = decodeEntities(buffer).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            buffer = ""
            guard !text.isEmpty else { return }
            blocks.append(TextBlock(kind: currentKind(), text: text))
        }

        let chars = Array(html.unicodeScalars)
        var i = 0
        let n = chars.count

        func hasPrefix(_ prefix: String, at index: Int) -> Bool {
            let p = Array(prefix.unicodeScalars)
            guard index + p.count <= n else { return false }
            for k in 0..<p.count where chars[index + k] != p[k] { return false }
            return true
        }

        func skip(until terminator: String, from index: Int) -> Int {
            var j = index
            while j < n {
                if hasPrefix(terminator, at: j) { return j + terminator.unicodeScalars.count }
                j += 1
            }
            return n
        }

        while i < n {
            let c = chars[i]
            if c != "<" {
                if skipDepth == 0 { buffer.unicodeScalars.append(c) }
                i += 1
                continue
            }
            // Комментарии, CDATA, DOCTYPE, инструкции.
            if hasPrefix("<!--", at: i) { i = skip(until: "-->", from: i + 4); continue }
            if hasPrefix("<![CDATA[", at: i) {
                let start = i + 9
                let end = skip(until: "]]>", from: start)
                if skipDepth == 0 {
                    buffer += String(String.UnicodeScalarView(chars[start..<max(start, end - 3)]))
                }
                i = end
                continue
            }
            if hasPrefix("<!", at: i) || hasPrefix("<?", at: i) { i = skip(until: ">", from: i + 2); continue }

            // Обычный тег.
            var j = i + 1
            var quote: Unicode.Scalar?
            while j < n {
                let ch = chars[j]
                if let q = quote { if ch == q { quote = nil } }
                else if ch == "\"" || ch == "'" { quote = ch }
                else if ch == ">" { break }
                j += 1
            }
            let inner = String(String.UnicodeScalarView(chars[(i + 1)..<min(j, n)]))
            i = min(j + 1, n)

            let isClosing = inner.hasPrefix("/")
            let isSelfClosing = inner.hasSuffix("/")
            let rawName = inner.drop(while: { $0 == "/" })
                .prefix(while: { !$0.isWhitespace && $0 != "/" && $0 != ">" })
            let name = (rawName.split(separator: ":").last.map(String.init) ?? "").lowercased()
            guard !name.isEmpty else { continue }

            if skipTags.contains(name) {
                if isSelfClosing { continue }
                if isClosing { skipDepth = max(0, skipDepth - 1) } else { skipDepth += 1 }
                continue
            }
            guard skipDepth == 0 else { continue }

            switch name {
            case "br":
                flush()
            case "hr":
                flush()
                blocks.append(TextBlock(kind: .empty, text: ""))
            case _ where blockTags.contains(name):
                flush()
                if isClosing {
                    if let index = openBlocks.lastIndex(of: name) {
                        openBlocks.removeSubrange(index...)
                    }
                } else if !isSelfClosing {
                    openBlocks.append(name)
                }
            default:
                break // inline-теги (span, em, a…) — просто пропускаем, текст остаётся
            }
        }
        flush()

        // Убираем повторяющиеся пустые строки.
        var cleaned: [TextBlock] = []
        for block in blocks {
            if block.kind == .empty && (cleaned.last?.kind == .empty || cleaned.isEmpty) { continue }
            cleaned.append(block)
        }
        let title = cleaned.first(where: { $0.kind == .heading })?.text
        return Result(title: title, blocks: cleaned)
    }

    // MARK: - Entities

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "shy": "",
        "copy": "©", "reg": "®", "trade": "™", "deg": "°", "middot": "·", "bull": "•",
        "eacute": "é", "egrave": "è", "agrave": "à", "aacute": "á", "ccedil": "ç",
        "ouml": "ö", "uuml": "ü", "auml": "ä", "iuml": "ï", "euml": "ë", "ntilde": "ñ",
        "thinsp": " ", "ensp": " ", "emsp": " ", "zwnj": "", "zwj": "", "times": "×", "prime": "′"
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            guard ch == "&",
                  let semicolon = text[index...].prefix(12).firstIndex(of: ";") else {
                result.append(ch)
                index = text.index(after: index)
                continue
            }
            let entity = String(text[text.index(after: index)..<semicolon])
            var replacement: String?
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                if let code = UInt32(entity.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                    replacement = String(Character(scalar))
                }
            } else if entity.hasPrefix("#") {
                if let code = UInt32(entity.dropFirst()), let scalar = Unicode.Scalar(code) {
                    replacement = String(Character(scalar))
                }
            } else {
                replacement = namedEntities[entity.lowercased()]
            }
            if let replacement {
                result += replacement
                index = text.index(after: semicolon)
            } else {
                result.append(ch)
                index = text.index(after: index)
            }
        }
        return result
    }
}
