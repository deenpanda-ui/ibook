import Foundation
import NaturalLanguage

/// Лингвистические помощники: предложение вокруг слова, начальная форма, часть речи.
enum TextTools {

    struct LexicalInfo {
        var lemma: String?
        var partOfSpeech: String?
    }

    /// Убирает знаки препинания по краям слова («“Hello,” → Hello»).
    static func cleanWord(_ word: String) -> String {
        word.trimmingCharacters(in: CharacterSet.letters.inverted)
    }

    /// Возвращает предложение, содержащее диапазон, и позицию слова внутри этого предложения.
    static func sentence(around range: NSRange, in paragraph: String) -> (text: String, wordRange: NSRange) {
        guard let swiftRange = Range(range, in: paragraph) else { return (paragraph, range) }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraph
        let sentenceRange = tokenizer.tokenRange(for: swiftRange)
        let sentenceNS = NSRange(sentenceRange, in: paragraph)
        let raw = (paragraph as NSString).substring(with: sentenceNS)
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let leading = (raw as NSString).range(of: trimmed).location
        let local = NSRange(location: range.location - sentenceNS.location - (leading == NSNotFound ? 0 : leading),
                            length: range.length)
        guard local.location >= 0, NSMaxRange(local) <= (trimmed as NSString).length else {
            return (trimmed, NSRange(location: NSNotFound, length: 0))
        }
        return (trimmed, local)
    }

    static func lexicalInfo(for wordRange: NSRange, in sentence: String) -> LexicalInfo {
        guard let range = Range(wordRange, in: sentence) else { return LexicalInfo() }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        let (lexical, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass)
        let (lemma, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
        return LexicalInfo(lemma: lemma?.rawValue.lowercased(), partOfSpeech: lexical.flatMap(russianName))
    }

    private static func russianName(_ tag: NLTag) -> String? {
        switch tag {
        case .noun: return "сущ."
        case .verb: return "глаг."
        case .adjective: return "прил."
        case .adverb: return "нареч."
        case .pronoun: return "местоим."
        case .preposition: return "предлог"
        case .conjunction: return "союз"
        case .determiner: return "определитель"
        case .interjection: return "междом."
        case .number: return "числ."
        case .particle: return "частица"
        default: return nil
        }
    }

    /// Находит слово в контексте (для подсветки в карточках).
    static func range(of word: String, in context: String) -> NSRange? {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
        let range = (context as NSString).range(of: pattern, options: [.regularExpression, .caseInsensitive])
        return range.location == NSNotFound ? nil : range
    }
}
