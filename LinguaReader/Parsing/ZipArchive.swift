import Foundation
import Compression

/// Минимальный читатель ZIP-архивов (для EPUB и FB2.ZIP) без сторонних библиотек.
/// Поддерживает методы «stored» (0) и «deflate» (8). Распаковка — системный фреймворк Compression.
struct ZipArchive {
    struct Entry {
        let path: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let bytes: [UInt8]
    private(set) var entries: [String: Entry] = [:]

    var paths: [String] { Array(entries.keys) }

    static func isZip(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04])
    }

    init(data: Data) throws {
        bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw BookImportError.invalidFile("Слишком маленький архив.") }

        // Ищем End Of Central Directory с конца файла.
        var eocd = -1
        let lowerBound = max(0, bytes.count - 65_557)
        var i = bytes.count - 22
        while i >= lowerBound {
            if u32(i) == 0x06054B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw BookImportError.invalidFile("Не найден каталог ZIP.") }

        let total = Int(u16(eocd + 10))
        var offset = Int(u32(eocd + 16))

        for _ in 0..<total {
            guard offset + 46 <= bytes.count, u32(offset) == 0x02014B50 else { break }
            let method = u16(offset + 10)
            let compressed = Int(u32(offset + 20))
            let uncompressed = Int(u32(offset + 24))
            let nameLength = Int(u16(offset + 28))
            let extraLength = Int(u16(offset + 30))
            let commentLength = Int(u16(offset + 32))
            let localOffset = Int(u32(offset + 42))
            let nameStart = offset + 46
            guard nameStart + nameLength <= bytes.count else { break }
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            if !name.hasSuffix("/") {
                entries[name] = Entry(path: name, method: method, compressedSize: compressed,
                                      uncompressedSize: uncompressed, localHeaderOffset: localOffset)
            }
            offset = nameStart + nameLength + extraLength + commentLength
        }
        guard !entries.isEmpty else { throw BookImportError.invalidFile("Архив пуст.") }
    }

    func contains(_ path: String) -> Bool { entry(for: path) != nil }

    private func entry(for path: String) -> Entry? {
        if let entry = entries[path] { return entry }
        if let decoded = path.removingPercentEncoding, let entry = entries[decoded] { return entry }
        let lower = path.lowercased()
        return entries.first { $0.key.lowercased() == lower }?.value
    }

    func extract(_ path: String) throws -> Data {
        guard let entry = entry(for: path) else {
            throw BookImportError.invalidFile("В архиве нет файла \(path).")
        }
        let header = entry.localHeaderOffset
        guard header + 30 <= bytes.count, u32(header) == 0x04034B50 else {
            throw BookImportError.invalidFile("Повреждён заголовок \(path).")
        }
        let start = header + 30 + Int(u16(header + 26)) + Int(u16(header + 28))
        let end = start + entry.compressedSize
        guard end <= bytes.count else { throw BookImportError.invalidFile("Обрезан файл \(path).") }
        let compressed = bytes[start..<end]

        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            guard let data = Self.inflate(compressed, expectedSize: entry.uncompressedSize) else {
                throw BookImportError.invalidFile("Не удалось распаковать \(path).")
            }
            return data
        default:
            throw BookImportError.invalidFile("Неподдерживаемое сжатие в \(path).")
        }
    }

    /// COMPRESSION_ZLIB в Apple Compression — это «сырой» DEFLATE (RFC 1951), как в ZIP.
    private static func inflate(_ input: ArraySlice<UInt8>, expectedSize: Int) -> Data? {
        guard expectedSize > 0 else { return Data() }
        guard !input.isEmpty else { return nil }
        var output = [UInt8](repeating: 0, count: expectedSize)
        let written = input.withUnsafeBufferPointer { source -> Int in
            output.withUnsafeMutableBufferPointer { destination -> Int in
                compression_decode_buffer(destination.baseAddress!, expectedSize,
                                          source.baseAddress!, source.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { return nil }
        return Data(output)
    }

    private func u16(_ i: Int) -> UInt16 {
        UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8
    }

    private func u32(_ i: Int) -> UInt32 {
        UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24
    }
}
