import Foundation
import UniformTypeIdentifiers

/// Единая точка входа: определяет формат файла и вызывает нужный парсер.
enum BookParser {

    static var supportedTypes: [UTType] {
        var types: [UTType] = [.epub]
        if let fb2 = UTType("com.montara.fb2") ?? UTType(filenameExtension: "fb2") { types.append(fb2) }
        types.append(contentsOf: [.xml, .zip, .data])
        return types
    }

    static func parse(data: Data, fileName: String) throws -> ParsedBook {
        let lowerName = fileName.lowercased()
        let fallbackTitle = fileName
            .replacingOccurrences(of: ".fb2.zip", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ".epub", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ".fb2", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ".zip", with: "", options: .caseInsensitive)

        if ZipArchive.isZip(data) {
            let zip = try ZipArchive(data: data)
            if zip.contains("META-INF/container.xml") || lowerName.hasSuffix(".epub") {
                return try EPUBParser.parse(zip: zip, fallbackTitle: fallbackTitle)
            }
            if let fb2Path = zip.paths.first(where: { $0.lowercased().hasSuffix(".fb2") }) {
                return try FB2Parser.parse(data: try zip.extract(fb2Path), fallbackTitle: fallbackTitle)
            }
            throw BookImportError.unsupported
        }

        // Не ZIP — ожидаем FB2 (XML).
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        guard head.contains("FictionBook") || lowerName.hasSuffix(".fb2") else {
            throw BookImportError.unsupported
        }
        return try FB2Parser.parse(data: data, fallbackTitle: fallbackTitle)
    }

    /// Разбирает файл в фоне и готовит модель для SwiftData.
    static func makeBook(from data: Data, fileName: String) async throws -> (ParsedBook, Data) {
        try await Task.detached(priority: .userInitiated) {
            let parsed = try parse(data: data, fileName: fileName)
            let content = try JSONEncoder().encode(parsed.content)
            return (parsed, content)
        }.value
    }
}
