import Foundation
import NaturalLanguage

/// Лингвистические помощники: границы слова и предложения, начальная форма, часть речи, примеры.
enum TextTools {

    struct LexicalInfo {
        var lemma: String?
        var partOfSpeech: String?
    }

    /// Убирает знаки препинания по краям слова («“Hello,” → Hello»).
    static func cleanWord(_ word: String) -> String {
        word.trimmingCharacters(in: CharacterSet.letters.inverted)
    }

    static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Границы слова и предложения

    private static func isLetter(_ text: NSString, _ index: Int) -> Bool {
        guard index >= 0, index < text.length,
              let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
        return CharacterSet.letters.contains(scalar)
    }

    private static func isWordCharacter(_ text: NSString, _ index: Int) -> Bool {
        guard index >= 0, index < text.length else { return false }
        if isLetter(text, index) { return true }
        // Апостроф и дефис внутри слова: don't, well-known.
        let c = text.character(at: index)
        if c == 0x27 || c == 0x2019 || c == 0x2D {
            return isLetter(text, index - 1) && isLetter(text, index + 1)
        }
        return false
    }

    /// Диапазон слова, в которое попадает символ index.
    static func wordRange(at index: Int, in text: NSString) -> NSRange? {
        guard isWordCharacter(text, index) else { return nil }
        var start = index
        var end = index
        while isWordCharacter(text, start - 1) { start -= 1 }
        while isWordCharacter(text, end + 1) { end += 1 }
        return NSRange(location: start, length: end - start + 1)
    }

    /// Сокращения, после которых точка не означает конец предложения.
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "mx", "dr", "st", "prof", "sr", "jr", "rev", "hon", "capt", "col", "gen",
        "lt", "sgt", "maj", "cpl", "gov", "sen", "rep", "pres", "fr", "mt", "ft", "ave", "rd", "blvd",
        "vs", "etc", "eg", "ie", "cf", "al", "approx", "dept", "est", "inc", "ltd", "co", "corp", "no",
        "nos", "vol", "vols", "pp", "p", "ch", "fig", "jan", "feb", "mar", "apr", "jun", "jul", "aug",
        "sep", "sept", "oct", "nov", "dec", "mon", "tue", "wed", "thu", "fri", "sat", "sun", "am", "pm",
        "us", "uk", "op", "ed", "esq", "messrs", "mme", "mlle"
    ]

    /// Заканчивается ли фрагмент сокращением вроде «Mr.», «e.g.», «J.».
    private static func endsWithAbbreviation(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(".") else { return false }
        let withoutDot = trimmed.dropLast()
        guard let lastWord = withoutDot.split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == "\"" || $0 == "“" }).last else {
            return false
        }
        let word = String(lastWord)
        // Инициал: «J.» или «J.R.R.»
        let letters = word.replacingOccurrences(of: ".", with: "")
        if letters != "I", letters != "A", letters.count <= 3, letters.allSatisfy(\.isUppercase), letters.allSatisfy(\.isLetter),
           word.count == letters.count * 2 - 1 || letters.count == 1 {
            return true
        }
        return abbreviations.contains(letters.lowercased())
    }

    /// Предложения абзаца с учётом сокращений (Mr., Mrs., Dr., e.g. …).
    static func sentenceRanges(in paragraph: String) -> [NSRange] {
        guard !paragraph.isEmpty else { return [] }
        let ns = paragraph as NSString
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraph
        tokenizer.setLanguage(.english)
        var raw: [NSRange] = []
        tokenizer.enumerateTokens(in: paragraph.startIndex..<paragraph.endIndex) { range, _ in
            raw.append(NSRange(range, in: paragraph))
            return true
        }
        var merged: [NSRange] = []
        for range in raw {
            if let last = merged.last, endsWithAbbreviation(ns.substring(with: last)) {
                // Следующая часть начинается с заглавной после «Mr.» — это всё ещё то же предложение.
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        // Обрезаем пробелы по краям.
        let spaces = CharacterSet.whitespacesAndNewlines
        return merged.compactMap { range in
            var start = range.location
            var end = NSMaxRange(range)
            while start < end, let c = Unicode.Scalar(ns.character(at: start)), spaces.contains(c) { start += 1 }
            while end > start, let c = Unicode.Scalar(ns.character(at: end - 1)), spaces.contains(c) { end -= 1 }
            return end > start ? NSRange(location: start, length: end - start) : nil
        }
    }

    /// Диапазон предложения (без пробелов по краям), содержащего символ index.
    static func sentenceRange(containing index: Int, in text: NSString) -> NSRange? {
        guard index >= 0, index < text.length else { return nil }
        let paragraphRange = text.paragraphRange(for: NSRange(location: index, length: 0))
        let paragraph = text.substring(with: paragraphRange)
        let local = index - paragraphRange.location
        let ranges = sentenceRanges(in: paragraph)
        // Символ может попасть в пробел между предложениями — берём ближайшее следующее.
        guard let sentence = ranges.first(where: { NSLocationInRange(local, $0) })
                ?? ranges.first(where: { $0.location > local }) ?? ranges.last else { return nil }
        return NSRange(location: paragraphRange.location + sentence.location, length: sentence.length)
    }

    /// Предложение вокруг диапазона внутри абзаца и позиция слова внутри этого предложения.
    static func sentence(around range: NSRange, in paragraph: String) -> (text: String, wordRange: NSRange) {
        let ns = paragraph as NSString
        guard let sentence = sentenceRange(containing: range.location, in: ns) else {
            return (paragraph, range)
        }
        let local = NSRange(location: range.location - sentence.location, length: range.length)
        guard local.location >= 0, NSMaxRange(local) <= sentence.length else {
            return (ns.substring(with: sentence), NSRange(location: NSNotFound, length: 0))
        }
        return (ns.substring(with: sentence), local)
    }

    // MARK: - Лексика

    static func lexicalInfo(for wordRange: NSRange, in sentence: String) -> LexicalInfo {
        guard let range = Range(wordRange, in: sentence) else { return LexicalInfo() }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        let (lexical, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass)
        let (lemma, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
        return LexicalInfo(lemma: lemma?.rawValue.lowercased(), partOfSpeech: lexical.flatMap(russianName))
    }

    static func russianName(_ tag: NLTag) -> String? {
        switch tag {
        case .noun: return "существительное"
        case .verb: return "глагол"
        case .adjective: return "прилагательное"
        case .adverb: return "наречие"
        case .pronoun: return "местоимение"
        case .preposition: return "предлог"
        case .conjunction: return "союз"
        case .determiner: return "определитель"
        case .interjection: return "междометие"
        case .number: return "числительное"
        case .particle: return "частица"
        default: return nil
        }
    }

    /// Слова предложения для «Разобрать»: уникальные, с частью речи и начальной формой.
    struct Token: Identifiable, Hashable {
        var id: String { word.lowercased() }
        let word: String
        let lemma: String?
        let partOfSpeech: String?
    }

    static func tokens(in sentence: String) -> [Token] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        var seen = Set<String>()
        var result: [Token] = []
        tagger.enumerateTags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitPunctuation, .omitWhitespace, .omitOther]) { tag, range in
            let word = String(sentence[range])
            let key = word.lowercased()
            guard word.rangeOfCharacter(from: .letters) != nil, !seen.contains(key) else { return true }
            seen.insert(key)
            let (lemma, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
            result.append(Token(word: word, lemma: lemma?.rawValue.lowercased(), partOfSpeech: tag.flatMap(russianName)))
            return true
        }
        return result
    }

    // MARK: - Поиск

    /// Находит слово в контексте (для подсветки в карточках).
    static func range(of word: String, in context: String) -> NSRange? {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
        let range = (context as NSString).range(of: pattern, options: [.regularExpression, .caseInsensitive])
        return range.location == NSNotFound ? nil : range
    }

    /// Другие предложения книги с этим словом («Примеры»).
    static func examples(of word: String, in content: BookContent, excluding current: String, limit: Int = 5) -> [String] {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        var result: [String] = []
        for chapter in content.chapters {
            for block in chapter.blocks where block.kind == .paragraph || block.kind == .poem || block.kind == .epigraph {
                let text = block.text
                guard regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { continue }
                let ns = text as NSString
                for range in sentenceRanges(in: text) {
                    let sentence = ns.substring(with: range)
                    if sentence != current, !result.contains(sentence),
                       regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) != nil {
                        result.append(sentence)
                        if result.count >= limit { return result }
                    }
                }
            }
        }
        return result
    }
}
