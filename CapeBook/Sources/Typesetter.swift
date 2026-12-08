import UIKit
import CoreText

// MARK: - Настройки чтения

enum PaperTheme: Int, CaseIterable {
    // номера совпадают с прежними темами, чтобы сохранённый выбор не сбился
    case light = 0, cream = 1, olive = 2, night = 3, parchment = 4, fantasy = 5, capetown = 6, bali = 7, fantasyNight = 8, capetownNight = 9, baliNight = 10

    var name: String {
        switch self {
        case .light: return "Светлая бумага"
        case .cream: return "Кремовая бумага"
        case .olive: return "Оливковая"
        case .night: return "Ночная"
        case .parchment: return "Пергамент"
        case .fantasy: return "Фентези"
        case .capetown: return "Кейптаун"
        case .bali: return "Бали"
        case .fantasyNight: return "Фентези ночь"
        case .capetownNight: return "Кейптаун ночь"
        case .baliNight: return "Бали ночь"
        }
    }
    var imageName: String {
        switch self {
        case .light: return "paper_light"
        case .cream: return "paper_cream"
        case .olive: return "paper_olive"
        case .night: return "paper_night"
        case .parchment: return "paper_parchment"
        case .fantasy: return "paper_fantasy"
        case .capetown: return "paper_capetown"
        case .bali: return "paper_bali"
        case .fantasyNight: return "paper_fantasy_night"
        case .capetownNight: return "paper_capetown_night"
        case .baliNight: return "paper_bali_night"
        }
    }
    /// фон-картинка (ваши обои) и средний цвет на случай, если картинки нет
    var image: UIImage? { UIImage(named: imageName + ".jpg") ?? UIImage(named: imageName) }
    var background: UIColor {
        switch self {
        case .light: return UIColor(red: 219/255, green: 208/255, blue: 195/255, alpha: 1)
        case .cream: return UIColor(red: 247/255, green: 229/255, blue: 203/255, alpha: 1)
        case .olive: return UIColor(red: 103/255, green: 106/255, blue: 81/255, alpha: 1)
        case .night: return UIColor(red: 36/255, green: 36/255, blue: 36/255, alpha: 1)
        case .parchment: return UIColor(red: 236/255, green: 192/255, blue: 128/255, alpha: 1)
        case .fantasy: return UIColor(red: 196/255, green: 184/255, blue: 136/255, alpha: 1)
        case .capetown: return UIColor(red: 215/255, green: 197/255, blue: 140/255, alpha: 1)
        case .bali: return UIColor(red: 210/255, green: 194/255, blue: 138/255, alpha: 1)
        case .fantasyNight: return UIColor(red: 18/255, green: 18/255, blue: 19/255, alpha: 1)
        case .capetownNight: return UIColor(red: 29/255, green: 26/255, blue: 22/255, alpha: 1)
        case .baliNight: return UIColor(red: 24/255, green: 22/255, blue: 20/255, alpha: 1)
        }
    }
    var text: UIColor {
        switch self {
        case .light: return UIColor(red: 0.12, green: 0.11, blue: 0.10, alpha: 1)
        case .cream: return UIColor(red: 0.20, green: 0.15, blue: 0.10, alpha: 1)
        case .olive: return UIColor(red: 0.05, green: 0.06, blue: 0.04, alpha: 1)
        case .night: return UIColor(red: 0.80, green: 0.78, blue: 0.74, alpha: 1)
        case .parchment: return UIColor(red: 0.22, green: 0.14, blue: 0.07, alpha: 1)   // тёмно-коричневые «чернила»
        case .fantasy, .capetown, .bali: return UIColor(red: 0x29/255, green: 0x27/255, blue: 0x1F/255, alpha: 1)   // #29271F
        case .fantasyNight, .capetownNight, .baliNight:
            return UIColor(red: 0.80, green: 0.76, blue: 0.68, alpha: 1)   // тёплый светлый текст, не режет глаза ночью
        }
    }
    var isDark: Bool { [.night, .fantasyNight, .capetownNight, .baliNight].contains(self) }
}

/// Шрифты для чтения (как в прежнем приложении + Literata)
enum ReaderFonts {
    static let all: [(family: String, title: String)] = [
        ("Literata", "Literata"),
        ("Georgia", "Georgia"),
        ("Times New Roman", "Times New Roman"),
        ("Baskerville", "Baskerville"),
        ("Palatino", "Palatino"),
        ("Charter", "Charter"),
        ("Iowan Old Style", "Iowan Old Style"),
        ("Verdana", "Verdana"),
        ("Trebuchet MS", "Trebuchet"),
        ("Arial", "Arial"),
        ("Helvetica Neue", "Helvetica")
    ]
}

struct ReaderSettings: Equatable {
    var fontFamily: String
    var fontSize: CGFloat
    var theme: PaperTheme
    var lineSpacing: CGFloat
    var topInset: CGFloat
    var lockOrientation: Bool
    var bottomInset: CGFloat = 30      // отступ текста от нижнего края
    var swapTapZones: Bool = false
    var fontWeight: Int = 0            // 0 обычный … 3 жирный
    var hyphenate: Bool = false
    var volumeKeys: Bool = false       // листать страницы кнопками громкости
    var voiceNotes: Bool = true        // голосовые заметки (язычок в книге)        // переносы слов по слогам     // тап слева — вперёд, справа — назад

    static func load() -> ReaderSettings {
        let d = UserDefaults.standard
        return ReaderSettings(
            fontFamily: d.string(forKey: "rs.fontFamily") ?? "Literata",
            fontSize: d.object(forKey: "rs.fontSize") as? CGFloat ?? 20,
            theme: PaperTheme(rawValue: d.integer(forKey: "rs.theme")) ?? .light,
            lineSpacing: d.object(forKey: "rs.lineSpacing") as? CGFloat ?? 4,
            topInset: d.object(forKey: "rs.topInset") as? CGFloat ?? 20,
            lockOrientation: d.bool(forKey: "rs.lockOrientation"),
            bottomInset: d.object(forKey: "rs.bottomInset") as? CGFloat ?? 30,
            swapTapZones: d.bool(forKey: "rs.swapTapZones"),
            fontWeight: 0,                       // настройка насыщенности убрана
            hyphenate: d.bool(forKey: "rs.hyphenate"),
            volumeKeys: d.bool(forKey: "rs.volumeKeys"),
            voiceNotes: d.object(forKey: "rs.voiceNotes") as? Bool ?? true)
    }
    func save() {
        let d = UserDefaults.standard
        d.set(fontFamily, forKey: "rs.fontFamily")
        d.set(fontSize, forKey: "rs.fontSize")
        d.set(theme.rawValue, forKey: "rs.theme")
        d.set(lineSpacing, forKey: "rs.lineSpacing")
        d.set(topInset, forKey: "rs.topInset")
        d.set(lockOrientation, forKey: "rs.lockOrientation")
        d.set(swapTapZones, forKey: "rs.swapTapZones")
        d.set(bottomInset, forKey: "rs.bottomInset")
        d.set(fontWeight, forKey: "rs.fontWeight")
        d.set(hyphenate, forKey: "rs.hyphenate")
        d.set(volumeKeys, forKey: "rs.volumeKeys")
        d.set(voiceNotes, forKey: "rs.voiceNotes")
    }
}

extension NSAttributedString.Key {
    /// абзац, который нужно выровнять по ширине
    static let ikJustify = NSAttributedString.Key("ik.justify")
}

// MARK: - Выравнивание по ширине только за счёт пробелов
// Системное выравнивание в iOS 26 раздвигает и сами буквы («П р е д п о л о ж и м»).
// Здесь строки верстаются по левому краю, затем недостающая до правого края ширина
// делится между пробелами строки. Замер идёт по настоящей вёрстке страниц,
// в несколько проходов — пока строки не дотянутся точно до края.
@discardableResult
func justifyByWordSpacing(_ storage: NSTextStorage, layout lm: NSLayoutManager, log: Bool = false) -> Int {
    let ns = storage.string as NSString
    var adjust: [(Int, CGFloat)] = []
    var g = 0
    let total = lm.numberOfGlyphs
    var logged = 0
    while g < total {
        var lineGlyphs = NSRange(location: 0, length: 0)
        let lineRect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &lineGlyphs)
        g = max(g + 1, NSMaxRange(lineGlyphs))
        guard lineGlyphs.length > 1, let tc = lm.textContainer(forGlyphAt: lineGlyphs.location, effectiveRange: nil) else { continue }
        let chars = lm.characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)
        guard chars.length > 1, NSMaxRange(chars) < ns.length else { continue }        // последняя строка текста
        guard storage.attribute(.ikJustify, at: chars.location, effectiveRange: nil) != nil else { continue }
        let lastChar = ns.character(at: NSMaxRange(chars) - 1)
        if lastChar == 10 || lastChar == 0x2028 || lastChar == 0x2029 { continue }   // последняя строка абзаца
        // последний видимый знак строки (пробелы в конце не считаются, дефис переноса — считается)
        var lastG = NSMaxRange(lineGlyphs) - 1
        while lastG > lineGlyphs.location {
            let ci = lm.characterIndexForGlyph(at: lastG)
            guard ci < ns.length else { break }
            let ch = ns.character(at: ci)
            if ch == 32 || ch == 0xA0 || ch == 10 || ch == 9 { lastG -= 1 } else { break }
        }
        let lastCI = lm.characterIndexForGlyph(at: lastG)
        var spaces: [Int] = []
        if lastCI > chars.location {
            for i in chars.location..<min(lastCI, NSMaxRange(chars)) {
                let ch = ns.character(at: i)
                if ch == 32 || ch == 0xA0 { spaces.append(i) }
            }
        }
        guard !spaces.isEmpty else { continue }
        // где кончается последний видимый знак: начало следующего глифа (если он в этой строке),
        // иначе — позиция последнего глифа + его ширина по шрифту
        let endX: CGFloat
        if lastG + 1 < NSMaxRange(lineGlyphs) {
            endX = lineRect.minX + lm.location(forGlyphAt: lastG + 1).x
        } else {
            var adv = CGSize.zero
            var glyph = lm.cgGlyph(at: lastG)
            let font = (storage.attribute(.font, at: min(lastCI, ns.length - 1), effectiveRange: nil) as? UIFont) ?? UIFont.systemFont(ofSize: 17)
            CTFontGetAdvancesForGlyphs(font as CTFont, .horizontal, &glyph, &adv, 1)
            endX = lineRect.minX + lm.location(forGlyphAt: lastG).x + adv.width
        }
        let target = tc.size.width
        let extra = target - endX - 0.3
        if log && logged < 4 {
            logged += 1
            let bound = lm.boundingRect(forGlyphRange: NSRange(location: lineGlyphs.location, length: lastG - lineGlyphs.location + 1), in: tc)
            Diagnostics.log(String(format: "justify: rect=%.1f..%.1f container=%.1f endX=%.1f bound=%.1f extra=%.1f spaces=%d",
                                   lineRect.minX, lineRect.maxX, target, endX, bound.maxX, extra, spaces.count))
        }
        guard extra > 0.3, extra < tc.size.width * 0.5 else { continue }
        let per = extra / CGFloat(spaces.count)
        for i in spaces { adjust.append((i, per)) }
    }
    if log {
        // сколько строк закончилось переносом (строка обрывается посреди слова)
        var hyph = 0, gi = 0
        while gi < total {
            var r = NSRange(location: 0, length: 0)
            lm.lineFragmentRect(forGlyphAt: gi, effectiveRange: &r)
            gi = max(gi + 1, NSMaxRange(r))
            let ch = lm.characterRange(forGlyphRange: r, actualGlyphRange: nil)
            let e = NSMaxRange(ch)
            if e > 0, e < ns.length,
               CharacterSet.letters.contains(UnicodeScalar(ns.character(at: e - 1)) ?? " "),
               CharacterSet.letters.contains(UnicodeScalar(ns.character(at: e)) ?? " ") { hyph += 1 }
        }
        Diagnostics.log("переносов в главе: \(hyph)")
    }
    guard !adjust.isEmpty else { return 0 }
    storage.beginEditing()
    for (i, k) in adjust {
        let old = (storage.attribute(.kern, at: i, effectiveRange: nil) as? CGFloat) ?? 0
        storage.addAttribute(.kern, value: old + k, range: NSRange(location: i, length: 1))
    }
    storage.endEditing()
    return adjust.count
}

// MARK: - Вёрстка главы в текст

struct ChapterText {
    let string: NSAttributedString
    let blockStarts: [Int]           // смещение начала каждого блока
    let anchors: [String: Int]       // id → смещение
}

enum Typesetter {
    static var family = "Literata"

    static func font(size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        if family == "Literata" {
            let name: String
            switch (bold, italic) {
            case (true, true): name = "Literata-BoldItalic"
            case (true, false): name = "Literata-Bold"
            case (false, true): name = "Literata-Italic"
            default: name = "Literata-Regular"
            }
            if let f = UIFont(name: name, size: size) { return f }
        }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        let desc = UIFontDescriptor(fontAttributes: [.family: family == "Literata" ? "Georgia" : family])
        let base = UIFont(descriptor: desc, size: size)
        if let d = base.fontDescriptor.withSymbolicTraits(traits) { return UIFont(descriptor: d, size: size) }
        return base
    }

    static func build(_ blocks: [Block], settings s: ReaderSettings, pageSize: CGSize) -> ChapterText {
        family = s.fontFamily
        let out = NSMutableAttributedString()
        var starts: [Int] = []
        var anchors: [String: Int] = [:]
        let color = s.theme.text

        for (i, b) in blocks.enumerated() {
            let start = out.length
            starts.append(start)
            for a in b.anchors { anchors[a] = start }

            let para = NSMutableParagraphStyle()
            if s.lineSpacing >= 0 {
                para.lineSpacing = s.lineSpacing
            } else {
                para.lineHeightMultiple = 1 + s.lineSpacing * 0.04   // −1…−6: строки плотнее обычного
            }
            para.hyphenationFactor = s.hyphenate && b.kind == .paragraph ? 1 : 0   // переносы — по настройке
            para.lineBreakStrategy = []
            var size = s.fontSize
            var forceBold = false
            var forceItalic = false

            switch b.kind {
            case .title(let lvl):
                size = s.fontSize * (lvl <= 1 ? 1.45 : lvl == 2 ? 1.3 : 1.15)
                forceBold = true
                para.alignment = .center
                para.paragraphSpacingBefore = i == 0 ? s.fontSize * 1.2 : s.fontSize * 2.2
                para.paragraphSpacing = s.fontSize * 1.4
            case .subtitle:
                para.alignment = .center
                forceBold = true
                para.paragraphSpacingBefore = s.fontSize * 0.8
                para.paragraphSpacing = s.fontSize * 0.8
            case .epigraph:
                forceItalic = true
                size = s.fontSize * 0.92
                para.alignment = .right
                para.headIndent = s.fontSize * 3
                para.firstLineHeadIndent = s.fontSize * 3
                para.paragraphSpacing = s.fontSize * 0.4
            case .poem:
                para.alignment = .left
                para.headIndent = s.fontSize * 2
                para.firstLineHeadIndent = s.fontSize * 2
            case .empty:
                para.paragraphSpacing = s.fontSize * 0.6
            case .image:
                para.alignment = .center
                para.paragraphSpacingBefore = s.fontSize * 0.6
                para.paragraphSpacing = s.fontSize * 0.6
            case .paragraph:
                para.alignment = .natural          // по ширине выравниваем сами — только пробелами (см. justifyByWordSpacing)
                para.firstLineHeadIndent = s.fontSize * 1.4
            }

            if b.kind == .image {
                if let data = b.imageData, let img = UIImage(data: data) {
                    // картинка целиком помещается на страницу
                    let maxW = pageSize.width, maxH = pageSize.height * 0.85
                    let k = min(1, maxW / max(1, img.size.width), maxH / max(1, img.size.height))
                    let att = NSTextAttachment()
                    att.image = img
                    att.bounds = CGRect(x: 0, y: 0, width: floor(img.size.width * k), height: floor(img.size.height * k))
                    let a = NSMutableAttributedString(attachment: att)
                    // у строки с картинкой — обычная высота: «плотный» межстрочный интервал
                    // сжимал её, и картинка наезжала на строку текста над ней
                    let imgPara = (para.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                    imgPara.lineHeightMultiple = 0
                    imgPara.lineSpacing = 0
                    imgPara.minimumLineHeight = 0
                    imgPara.maximumLineHeight = 0
                    imgPara.alignment = .center
                    imgPara.firstLineHeadIndent = 0
                    imgPara.headIndent = 0
                    imgPara.paragraphSpacingBefore = max(imgPara.paragraphSpacingBefore, s.fontSize * 0.6)
                    imgPara.paragraphSpacing = max(imgPara.paragraphSpacing, s.fontSize * 0.6)
                    a.addAttribute(.paragraphStyle, value: imgPara, range: NSRange(location: 0, length: a.length))
                    out.append(a)
                } else {
                    out.append(NSAttributedString(string: " ", attributes: [.font: font(size: size, bold: false, italic: false), .paragraphStyle: para]))
                }
            } else if b.kind == .empty {
                out.append(NSAttributedString(string: " ", attributes: [.font: font(size: size, bold: false, italic: false), .paragraphStyle: para]))
            } else {
                for r in b.runs {
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: font(size: size, bold: r.bold || forceBold, italic: r.italic || forceItalic),
                        .foregroundColor: color,
                        .paragraphStyle: para
                    ]
                    if b.kind == .paragraph { attrs[.ikJustify] = true }
                    out.append(NSAttributedString(string: r.text, attributes: attrs))
                }
            }
            if i < blocks.count - 1 {
                out.append(NSAttributedString(string: "\n", attributes: [.font: font(size: size, bold: false, italic: false), .paragraphStyle: para]))
            }
        }
        if out.length == 0 {
            out.append(NSAttributedString(string: " ", attributes: [.font: font(size: s.fontSize, bold: false, italic: false)]))
        }
        // насыщенность: буквы чуть «обводятся» цветом текста — работает для любого шрифта
        let stroke: [CGFloat] = [0, -1.5, -3, -4.5]
        if s.fontWeight > 0, s.fontWeight < stroke.count {
            out.addAttributes([.strokeWidth: stroke[s.fontWeight], .strokeColor: color], range: NSRange(location: 0, length: out.length))
        }
        // язык текста — нужен системе, чтобы правильно делить слова на слоги для переноса
        if s.hyphenate, out.length > 0 {
            let sample = (out.string as NSString).substring(to: min(out.length, 2000))
            let cyr = sample.unicodeScalars.filter { (0x400...0x4FF).contains($0.value) }.count
            let lang = cyr > sample.count / 10 ? "ru" : "en"
            out.addAttribute(NSAttributedString.Key(rawValue: kCTLanguageAttributeName as String), value: lang,
                             range: NSRange(location: 0, length: out.length))
            if ChapterPages.logOnce {
                Diagnostics.log("переносы: язык \(lang), доступно: \(CFStringIsHyphenationAvailableForLocale(Locale(identifier: lang) as CFLocale))")
            }
        }
        return ChapterText(string: out, blockStarts: starts, anchors: anchors)
    }
}

// MARK: - Разбивка главы на страницы
// Одна вёрстка на всю главу: каждая страница — свой «контейнер» общего текста.
// Поэтому абзац, перешедший на следующую страницу, продолжается без лишнего отступа,
// а выравнивание по ширине сохраняется до последней строки страницы.

final class ChapterPages {
    let text: ChapterText
    let storage: NSTextStorage
    let layout: NSLayoutManager
    private(set) var containers: [NSTextContainer] = []
    private(set) var ranges: [NSRange] = []

    init(text: ChapterText, pageSize: CGSize) {
        self.text = text
        storage = NSTextStorage(attributedString: text.string)
        layout = NSLayoutManager()
        layout.usesFontLeading = true
        storage.addLayoutManager(layout)
        self.pageSize = pageSize
        paginate()
        // выравнивание по ширине пробелами — по готовым страницам, 3 прохода с уточнением
        for pass in 0..<3 {
            for c in containers { layout.ensureLayout(for: c) }
            if justifyByWordSpacing(storage, layout: layout, log: pass < 2 && ChapterPages.logOnce) == 0 { break }
        }
        ChapterPages.logOnce = false
        paginate()
    }
    private let pageSize: CGSize
    static var logOnce = true

    /// Разложить текст по страницам (добавляет недостающие страницы, убирает пустые, пересчитывает диапазоны)
    private func paginate() {
        var safety = 0
        ranges = []
        var idx = 0
        while safety < 5000 {
            safety += 1
            let container: NSTextContainer
            if idx < containers.count {
                container = containers[idx]
            } else {
                container = NSTextContainer(size: pageSize)
                container.lineFragmentPadding = 0
                layout.addTextContainer(container)
                containers.append(container)
            }
            let glyphs = layout.glyphRange(for: container)
            if glyphs.length == 0 { break }
            let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            ranges.append(chars)
            idx += 1
            if NSMaxRange(chars) >= storage.length { break }
        }
        // лишние пустые страницы в конце — убрать
        while containers.count > max(1, ranges.count) {
            layout.removeTextContainer(at: containers.count - 1)
            containers.removeLast()
        }
        if containers.isEmpty {
            let c = NSTextContainer(size: pageSize)
            c.lineFragmentPadding = 0
            layout.addTextContainer(c)
            containers = [c]
        }
        if ranges.isEmpty { ranges = [NSRange(location: 0, length: storage.length)] }
    }

    var count: Int { containers.count }

    func page(containing offset: Int) -> Int {
        for (i, r) in ranges.enumerated() where offset < NSMaxRange(r) { return i }
        return max(0, ranges.count - 1)
    }
}
