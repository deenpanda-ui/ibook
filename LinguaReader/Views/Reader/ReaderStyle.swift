import SwiftUI
import UIKit

enum ReaderPrefs {
    static let fontSize = "reader.fontSize"
    static let font = "reader.font"
    static let lineSpacing = "reader.lineSpacing"
    static let theme = "reader.theme"
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper, sepia, mist, night
    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: "Бумага"
        case .sepia: "Сепия"
        case .mist: "Туман"
        case .night: "Ночь"
        }
    }

    var background: UIColor {
        switch self {
        case .paper: UIColor(hex: 0xFBF9F4)
        case .sepia: UIColor(hex: 0xF3E8D0)
        case .mist: UIColor(hex: 0xE8ECF1)
        case .night: UIColor(hex: 0x141519)
        }
    }

    var text: UIColor {
        switch self {
        case .paper: UIColor(hex: 0x1F1E1C)
        case .sepia: UIColor(hex: 0x4A3826)
        case .mist: UIColor(hex: 0x1E2631)
        case .night: UIColor(hex: 0xD8D4CC)
        }
    }

    var secondaryText: UIColor { text.withAlphaComponent(0.62) }

    var accent: UIColor {
        switch self {
        case .paper, .mist: UIColor(hex: 0x5856D6)
        case .sepia: UIColor(hex: 0xA0522D)
        case .night: UIColor(hex: 0x9A98FF)
        }
    }

    var highlight: UIColor { accent.withAlphaComponent(isDark ? 0.28 : 0.16) }

    /// Цвет «пузыря» перевода (текст в нём белый).
    var popover: UIColor {
        switch self {
        case .paper, .mist: UIColor(hex: 0x4F4CC9)
        case .sepia: UIColor(hex: 0x9A4A26)
        case .night: UIColor(hex: 0x4644B0)
        }
    }

    /// Цвет текста выделенного слова поверх «таблетки».
    var highlightedWordText: UIColor { isDark ? background : .white }

    var isDark: Bool { self == .night }

    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

enum ReaderFont: String, CaseIterable, Identifiable {
    case newYork, sfPro, charter, georgia
    var id: String { rawValue }

    var title: String {
        switch self {
        case .newYork: "New York"
        case .sfPro: "SF Pro"
        case .charter: "Charter"
        case .georgia: "Georgia"
        }
    }

    func uiFont(size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        let weight: UIFont.Weight = bold ? .semibold : .regular
        let base: UIFont
        switch self {
        case .newYork:
            let system = UIFont.systemFont(ofSize: size, weight: weight)
            base = system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        case .sfPro:
            base = UIFont.systemFont(ofSize: size, weight: weight)
        case .charter:
            base = UIFont(name: bold ? "Charter-Bold" : "Charter-Roman", size: size) ?? .systemFont(ofSize: size, weight: weight)
        case .georgia:
            base = UIFont(name: bold ? "Georgia-Bold" : "Georgia", size: size) ?? .systemFont(ofSize: size, weight: weight)
        }
        guard italic else { return base }
        var traits = base.fontDescriptor.symbolicTraits
        traits.insert(.traitItalic)
        if let descriptor = base.fontDescriptor.withSymbolicTraits(traits) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }
}

struct ReaderStyle: Hashable {
    var fontSize: CGFloat
    var font: ReaderFont
    var lineSpacing: CGFloat
    var theme: ReaderTheme
}

/// Сборка NSAttributedString главы с книжной типографикой.
enum ReaderTextBuilder {
    private static let wordRegex = try! NSRegularExpression(pattern: "[A-Za-z]+(?:['’][A-Za-z]+)*")
    private static let languageKey = NSAttributedString.Key("NSLanguage")

    static func build(chapter: Chapter, style: ReaderStyle, vocabulary: Set<String>) -> NSAttributedString {
        let size = style.fontSize
        let theme = style.theme
        let result = NSMutableAttributedString()

        for (index, block) in chapter.blocks.enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = style.lineSpacing
            paragraph.hyphenationFactor = 0.85
            var font = style.font.uiFont(size: size)
            var color = theme.text
            var text = block.text

            switch block.kind {
            case .heading:
                font = style.font.uiFont(size: size * 1.3, bold: true)
                paragraph.alignment = .center
                paragraph.lineHeightMultiple = 1.15
                paragraph.hyphenationFactor = 0
                paragraph.paragraphSpacingBefore = index == 0 ? 4 : size * 1.4
                paragraph.paragraphSpacing = size * 0.9
            case .subtitle:
                font = style.font.uiFont(size: size * 1.05, bold: true)
                paragraph.alignment = .center
                paragraph.paragraphSpacingBefore = size * 0.8
                paragraph.paragraphSpacing = size * 0.6
            case .paragraph:
                paragraph.alignment = .justified
                paragraph.firstLineHeadIndent = size * 1.3
                paragraph.paragraphSpacing = size * 0.35
            case .poem:
                font = style.font.uiFont(size: size * 0.96, italic: true)
                paragraph.headIndent = size * 2
                paragraph.firstLineHeadIndent = size * 2
                paragraph.paragraphSpacing = size * 0.1
            case .epigraph:
                font = style.font.uiFont(size: size * 0.92, italic: true)
                color = theme.secondaryText
                paragraph.headIndent = size * 4
                paragraph.firstLineHeadIndent = size * 4
                paragraph.paragraphSpacing = size * 0.2
            case .author:
                font = style.font.uiFont(size: size * 0.88, bold: true)
                color = theme.secondaryText
                paragraph.alignment = .right
                paragraph.paragraphSpacing = size * 1.0
            case .empty:
                text = ""
                font = style.font.uiFont(size: size * 0.6)
            }

            if index < chapter.blocks.count - 1 { text += "\n" }
            result.append(NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph,
                languageKey: "en"
            ]))
        }

        if !vocabulary.isEmpty {
            markVocabulary(in: result, vocabulary: vocabulary, color: theme.accent)
        }
        return result
    }

    /// Подчёркивает пунктиром слова, которые уже есть в «Учить слова».
    private static func markVocabulary(in text: NSMutableAttributedString, vocabulary: Set<String>, color: UIColor) {
        let string = text.string
        let ns = string as NSString
        wordRegex.enumerateMatches(in: string, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let range = match?.range else { return }
            if vocabulary.contains(ns.substring(with: range).lowercased()) {
                text.addAttributes([
                    .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
                    .underlineColor: color
                ], range: range)
            }
        }
    }
}
