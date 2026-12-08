import SwiftUI
import UIKit

/// Ключи настроек чтения.
enum ReaderPrefs {
    static let fontSize = "reader.fontSize"
    static let font = "reader.font"
    static let lineSpacing = "reader.lineSpacing2"
    static let sideMargin = "reader.sideMargin"
    static let verticalMargin = "reader.verticalMargin"
    static let dayTheme = "reader.dayTheme"
    static let nightTheme = "reader.nightTheme"
    static let customDayBG = "reader.customDayBG"
    static let customDayText = "reader.customDayText"
    static let customNightBG = "reader.customNightBG"
    static let customNightText = "reader.customNightText"
    static let translationScale = "reader.translationScale"
    static let tapTranslatesSentence = "reader.tapTranslatesSentence"
    static let targetLanguage = "translation.target"
    static let voiceGender = "voice.gender"
    static let voiceRate = "voice.rate"
    static let voiceRegion = "voice.region"

    enum Defaults {
        static let fontSize: Double = 22
        static let font = ReaderFont.newYork.rawValue
        static let lineSpacing: Double = 1.3
        static let sideMargin: Double = 25
        static let verticalMargin: Double = 20
        static let translationScale: Double = 1.0
    }
}

/// Фирменная палитра Montara.
enum Palette {
    static let coral = UIColor(hex: 0xE0574F)
    static let coralDark = UIColor(hex: 0xE8645C)
    static var coralColor: Color { Color(uiColor: coral) }
    /// Спокойный серый фон экранов.
    static let screenLight = UIColor(hex: 0xF2F2F2)
    static let screenDark = UIColor(hex: 0x2B2B2D)
    static let skipBlue = Color(uiColor: UIColor(hex: 0x6F8BAA))
    static let learnGreen = Color(uiColor: UIColor(hex: 0x6FA47C))
}

/// Тема страницы книги.
struct ReaderTheme: Hashable, Identifiable {
    let id: String
    let name: String
    let isDark: Bool
    let backgroundHex: UInt32
    let textHex: UInt32

    var background: UIColor { UIColor(hex: backgroundHex) }
    var text: UIColor { UIColor(hex: textHex) }
    var secondaryText: UIColor { text.withAlphaComponent(0.62) }
    var accent: UIColor { isDark ? Palette.coralDark : Palette.coral }
    var highlight: UIColor { accent.withAlphaComponent(isDark ? 0.26 : 0.16) }
    var popover: UIColor { isDark ? UIColor(hex: 0xD9564E) : UIColor(hex: 0xDE5A52) }
    var highlightedWordText: UIColor { .white }
    var colorScheme: ColorScheme { isDark ? .dark : .light }

    static let customID = "custom"

    static let dayThemes: [ReaderTheme] = [
        ReaderTheme(id: "original", name: "Original", isDark: false, backgroundHex: 0xF0F0F0, textHex: 0x141414),
        ReaderTheme(id: "paper", name: "Бумага", isDark: false, backgroundHex: 0xFBF8F1, textHex: 0x22201C),
        ReaderTheme(id: "sepia", name: "Сепия", isDark: false, backgroundHex: 0xF3E8D0, textHex: 0x4A3826),
        ReaderTheme(id: "mint", name: "Мята", isDark: false, backgroundHex: 0xE5F1EA, textHex: 0x1D2C25),
        ReaderTheme(id: "sky", name: "Небо", isDark: false, backgroundHex: 0xE6EDF5, textHex: 0x1D2632),
        ReaderTheme(id: "rose", name: "Роза", isDark: false, backgroundHex: 0xF7EBEA, textHex: 0x3A2524),
        ReaderTheme(id: "white", name: "Белая", isDark: false, backgroundHex: 0xFFFFFF, textHex: 0x000000)
    ]

    static let nightThemes: [ReaderTheme] = [
        ReaderTheme(id: "graphite", name: "Графит", isDark: true, backgroundHex: 0x2E2E2E, textHex: 0xE8E8E8),
        ReaderTheme(id: "oled", name: "Чёрная", isDark: true, backgroundHex: 0x000000, textHex: 0xCFCFCF),
        ReaderTheme(id: "dusk", name: "Сумерки", isDark: true, backgroundHex: 0x1F2230, textHex: 0xD8DAE6),
        ReaderTheme(id: "coffee", name: "Кофе", isDark: true, backgroundHex: 0x2A2420, textHex: 0xE3D6C6),
        ReaderTheme(id: "forest", name: "Лес", isDark: true, backgroundHex: 0x1E2622, textHex: 0xD3E0D8),
        ReaderTheme(id: "midnight", name: "Полночь", isDark: true, backgroundHex: 0x141A26, textHex: 0xC9D3E3)
    ]

    static func themes(dark: Bool) -> [ReaderTheme] { dark ? nightThemes : dayThemes }

    static func custom(dark: Bool, backgroundHex: String, textHex: String) -> ReaderTheme {
        let fallback = dark ? nightThemes[0] : dayThemes[0]
        return ReaderTheme(id: customID, name: "Пользовательская", isDark: dark,
                           backgroundHex: UInt32(backgroundHex, radix: 16) ?? fallback.backgroundHex,
                           textHex: UInt32(textHex, radix: 16) ?? fallback.textHex)
    }

    /// Тема по id для дневного или ночного режима.
    static func resolve(id: String, dark: Bool, customBG: String, customText: String) -> ReaderTheme {
        if id == customID { return custom(dark: dark, backgroundHex: customBG, textHex: customText) }
        return themes(dark: dark).first { $0.id == id } ?? themes(dark: dark)[0]
    }
}

enum ReaderFont: String, CaseIterable, Identifiable {
    case newYork, iowan, palatino, charter, georgia, baskerville, sfPro
    var id: String { rawValue }

    var title: String {
        switch self {
        case .newYork: "New York"
        case .iowan: "Iowan"
        case .palatino: "Palatino"
        case .charter: "Charter"
        case .georgia: "Georgia"
        case .baskerville: "Baskerville"
        case .sfPro: "SF Pro"
        }
    }

    private var names: (regular: String, bold: String)? {
        switch self {
        case .iowan: ("IowanOldStyle-Roman", "IowanOldStyle-Bold")
        case .palatino: ("Palatino-Roman", "Palatino-Bold")
        case .charter: ("Charter-Roman", "Charter-Bold")
        case .georgia: ("Georgia", "Georgia-Bold")
        case .baskerville: ("Baskerville", "Baskerville-Bold")
        case .newYork, .sfPro: nil
        }
    }

    func uiFont(size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        let weight: UIFont.Weight = bold ? .semibold : .regular
        let base: UIFont
        if let names {
            base = UIFont(name: bold ? names.bold : names.regular, size: size) ?? .systemFont(ofSize: size, weight: weight)
        } else if self == .newYork {
            let system = UIFont.systemFont(ofSize: size, weight: weight)
            base = system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        } else {
            base = UIFont.systemFont(ofSize: size, weight: weight)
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
    var sideMargin: CGFloat
    var verticalMargin: CGFloat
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
                paragraph.lineHeightMultiple = 1.1
                paragraph.hyphenationFactor = 0
                paragraph.paragraphSpacingBefore = index == 0 ? 0 : size * 1.2
                paragraph.paragraphSpacing = size * 0.8
            case .subtitle:
                font = style.font.uiFont(size: size * 1.05, bold: true)
                paragraph.alignment = .center
                paragraph.paragraphSpacingBefore = size * 0.6
                paragraph.paragraphSpacing = size * 0.5
            case .paragraph:
                paragraph.alignment = .justified
                paragraph.firstLineHeadIndent = size * 1.2
                paragraph.paragraphSpacing = size * 0.3
            case .poem:
                font = style.font.uiFont(size: size * 0.96, italic: true)
                paragraph.headIndent = size * 1.6
                paragraph.firstLineHeadIndent = size * 1.6
                paragraph.paragraphSpacing = size * 0.1
            case .epigraph:
                font = style.font.uiFont(size: size * 0.9, italic: true)
                color = theme.secondaryText
                paragraph.headIndent = size * 3
                paragraph.firstLineHeadIndent = size * 3
                paragraph.paragraphSpacing = size * 0.2
            case .author:
                font = style.font.uiFont(size: size * 0.86, bold: true)
                color = theme.secondaryText
                paragraph.alignment = .right
                paragraph.paragraphSpacing = size * 0.9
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

    /// Подчёркивает пунктиром слова, которые уже есть в «Учить».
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

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let value = (Int(max(0, min(1, r)) * 255) << 16) | (Int(max(0, min(1, g)) * 255) << 8) | Int(max(0, min(1, b)) * 255)
        return String(format: "%06X", value)
    }
}
