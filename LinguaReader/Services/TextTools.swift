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

    /// Диапазон предложения (без пробелов по краям), содержащего символ index.
    static func sentenceRange(containing index: Int, in text: NSString) -> NSRange? {
        guard index >= 0, index < text.length else { return nil }
        let paragraphRange = text.paragraphRange(for: NSRange(location: index, length: 0))
        let paragraph = text.substring(with: paragraphRange)
        let ns = paragraph as NSString
        let local = index - paragraphRange.location
        guard local >= 0, local < ns.length,
              let range = Range(NSRange(location: local, length: 1), in: paragraph) else { return nil }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraph
        let sentence = NSRange(tokenizer.tokenRange(for: range), in: paragraph)

        var start = sentence.location
        var end = NSMaxRange(sentence)
        let spaces = CharacterSet.whitespacesAndNewlines
        while start < end, let s = Unicode.Scalar(ns.character(at: start)), spaces.contains(s) { start += 1 }
        while end > start, let s = Unicode.Scalar(ns.character(at: end - 1)), spaces.contains(s) { end -= 1 }
        guard end > start else { return nil }
        return NSRange(location: paragraphRange.location + start, length: end - start)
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
        let tokenizer = NLTokenizer(unit: .sentence)
        var result: [String] = []
        for chapter in content.chapters {
            for block in chapter.blocks where block.kind == .paragraph || block.kind == .poem || block.kind == .epigraph {
                let text = block.text
                guard regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { continue }
                tokenizer.string = text
                tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
                    let sentence = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
                    if sentence != current, !result.contains(sentence),
                       regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) != nil {
                        result.append(sentence)
                    }
                    return result.count < limit
                }
                if result.count >= limit { return result }
            }
        }
        return result
    }
}
