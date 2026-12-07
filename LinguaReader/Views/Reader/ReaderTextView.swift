import SwiftUI
import UIKit

struct WordTapInfo {
    let word: String
    let paragraph: String
    let range: NSRange    // диапазон слова внутри paragraph
    let anchor: CGRect    // где слово на экране (координаты окна)
}

struct SentenceTapInfo {
    let text: String
    let paragraph: String
    let anchor: CGRect
}

/// Текст книги с жестами:
/// • одно касание — перевод предложения;
/// • двойное касание — перевод слова;
/// • долгое нажатие — выделение текста (перевод выделенного появляется сам);
/// • прокрутка вниз прячет меню чтения, прокрутка вверх — показывает.
struct ReaderTextView: UIViewRepresentable {
    let chapter: Chapter
    let style: ReaderStyle
    let vocabulary: Set<String>
    let initialProgress: Double
    let isCardVisible: Bool
    let chromeVisible: Bool
    var onWord: (WordTapInfo) -> Void
    var onSentence: (SentenceTapInfo) -> Void
    var onDismiss: () -> Void
    var onProgress: (Double) -> Void
    var onChrome: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> ReaderUITextView {
        let textView = ReaderUITextView(usingTextLayoutManager: false)
        textView.isEditable = false
        textView.isSelectable = false
        textView.backgroundColor = .clear
        textView.contentInsetAdjustmentBehavior = .never
        textView.textContainerInset = UIEdgeInsets(top: 110, left: 22, bottom: 220, right: 22)
        textView.textContainer.lineFragmentPadding = 0
        textView.alwaysBounceVertical = true
        textView.dataDetectorTypes = []
        textView.layoutManager.allowsNonContiguousLayout = false
        textView.delegate = context.coordinator

        let coordinator = context.coordinator
        textView.layer.insertSublayer(coordinator.highlightLayer, at: 0)

        let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.require(toFail: doubleTap)
        let longPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.4
        for gesture in [doubleTap, singleTap, longPress] as [UIGestureRecognizer] {
            gesture.delegate = coordinator
            textView.addGestureRecognizer(gesture)
        }

        coordinator.textView = textView
        return textView
    }

    func updateUIView(_ textView: ReaderUITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.chromeVisible = chromeVisible
        textView.tintColor = style.theme.accent
        textView.indicatorStyle = style.theme.isDark ? .white : .black

        let key = Coordinator.RenderKey(chapterID: chapter.id, style: style, vocabularyHash: vocabulary.hashValue)
        if coordinator.renderKey != key {
            let sameChapter = coordinator.renderKey?.chapterID == chapter.id
            let fraction = sameChapter ? coordinator.currentFraction() : initialProgress
            coordinator.renderKey = key
            coordinator.render(chapter: chapter, style: style, vocabulary: vocabulary, restoreTo: fraction)
        }

        if coordinator.wasCardVisible && !isCardVisible {
            coordinator.clearHighlight()
            coordinator.exitSelectionMode()
        }
        coordinator.wasCardVisible = isCardVisible
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        struct RenderKey: Hashable {
            var chapterID: UUID
            var style: ReaderStyle
            var vocabularyHash: Int
        }

        var parent: ReaderTextView
        weak var textView: UITextView?
        var renderKey: RenderKey?
        var wasCardVisible = false
        var chromeVisible = true
        let highlightLayer = CAShapeLayer()

        private var text: NSString = ""
        private var recolored: (range: NSRange, color: UIColor)?
        private var isMutating = false
        private var selectionTask: Task<Void, Never>?
        private var lastEmittedSelection: NSRange?
        private var lastOffsetY: CGFloat = 0

        init(parent: ReaderTextView) { self.parent = parent }

        private var theme: ReaderTheme { parent.style.theme }

        // MARK: Rendering

        func render(chapter: Chapter, style: ReaderStyle, vocabulary: Set<String>, restoreTo fraction: Double) {
            guard let textView else { return }
            clearHighlight()
            exitSelectionMode()
            isMutating = true
            let attributed = ReaderTextBuilder.build(chapter: chapter, style: style, vocabulary: vocabulary)
            text = attributed.string as NSString
            textView.attributedText = attributed
            isMutating = false

            Task { @MainActor [weak textView] in
                guard let textView else { return }
                textView.layoutManager.ensureLayout(for: textView.textContainer)
                textView.layoutIfNeeded()
                let maxY = max(0, textView.contentSize.height - textView.bounds.height)
                textView.setContentOffset(CGPoint(x: 0, y: CGFloat(fraction) * maxY), animated: false)
            }
        }

        func currentFraction() -> Double {
            guard let textView else { return 0 }
            let maxY = textView.contentSize.height - textView.bounds.height
            guard maxY > 0 else { return 0 }
            return Double(min(max(textView.contentOffset.y / maxY, 0), 1))
        }

        // MARK: Geometry

        /// Индекс символа под пальцем (nil, если палец не на тексте).
        private func characterIndex(at point: CGPoint) -> Int? {
            guard let textView, text.length > 0 else { return nil }
            let layoutManager = textView.layoutManager
            let container = textView.textContainer
            let inset = textView.textContainerInset
            let local = CGPoint(x: point.x - inset.left, y: point.y - inset.top)
            var fraction: CGFloat = 0
            let glyph = layoutManager.glyphIndex(for: local, in: container, fractionOfDistanceThroughGlyph: &fraction)
            guard glyph < layoutManager.numberOfGlyphs else { return nil }
            let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            guard glyphRect.insetBy(dx: -6, dy: -4).contains(local) else { return nil }
            let index = layoutManager.characterIndexForGlyph(at: glyph)
            return index < text.length ? index : nil
        }

        /// Прямоугольники строк диапазона (в координатах текста), по высоте шрифта.
        private func lineRects(for range: NSRange) -> [CGRect] {
            guard let textView, NSMaxRange(range) <= text.length else { return [] }
            let layoutManager = textView.layoutManager
            let container = textView.textContainer
            let inset = textView.textContainerInset
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let fontHeight = parent.style.fontSize * 1.32
            var rects: [CGRect] = []
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, usedRect, _, lineGlyphs, _ in
                let part = NSIntersectionRange(lineGlyphs, glyphs)
                guard part.length > 0 else { return }
                let bounds = layoutManager.boundingRect(forGlyphRange: part, in: container)
                let height = min(usedRect.height, fontHeight)
                rects.append(CGRect(x: bounds.minX + inset.left - 4,
                                    y: usedRect.maxY - height + inset.top - 1,
                                    width: bounds.width + 8,
                                    height: height + 3))
            }
            return rects
        }

        private func screenRect(_ rects: [CGRect]) -> CGRect {
            guard let textView else { return .zero }
            let union = rects.reduce(CGRect.null) { $0.union($1) }
            return union.isNull ? .zero : textView.convert(union, to: nil)
        }

        private func paragraph(around range: NSRange) -> (text: String, range: NSRange) {
            let paragraphRange = text.paragraphRange(for: range)
            var paragraph = text.substring(with: paragraphRange)
            if paragraph.hasSuffix("\n") { paragraph.removeLast() }
            return (paragraph, paragraphRange)
        }

        // MARK: Highlight

        /// Подсвечивает слово «таблеткой» или предложение мягким фоном. Возвращает место на экране.
        private func highlight(_ range: NSRange, isWord: Bool) -> CGRect {
            clearHighlight()
            let rects = lineRects(for: range)
            let path = UIBezierPath()
            for rect in rects {
                path.append(UIBezierPath(roundedRect: rect, cornerRadius: isWord ? 8 : 6))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            highlightLayer.path = path.cgPath
            highlightLayer.fillColor = (isWord ? theme.accent : theme.highlight).cgColor
            CATransaction.commit()

            if isWord, let storage = textView?.textStorage, NSMaxRange(range) <= storage.length {
                let original = storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? UIColor ?? theme.text
                isMutating = true
                storage.addAttribute(.foregroundColor, value: theme.highlightedWordText, range: range)
                isMutating = false
                recolored = (range, original)
            }
            return screenRect(rects)
        }

        func clearHighlight() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            highlightLayer.path = nil
            CATransaction.commit()
            if let recolored, let storage = textView?.textStorage, NSMaxRange(recolored.range) <= storage.length {
                isMutating = true
                storage.addAttribute(.foregroundColor, value: recolored.color, range: recolored.range)
                isMutating = false
            }
            recolored = nil
        }

        // MARK: Selection mode (долгое нажатие)

        func exitSelectionMode() {
            selectionTask?.cancel()
            lastEmittedSelection = nil
            guard let textView, textView.isSelectable else { return }
            isMutating = true
            textView.selectedRange = NSRange(location: 0, length: 0)
            textView.isSelectable = false
            textView.resignFirstResponder()
            isMutating = false
        }

        // MARK: Gestures

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let textView else { return }
            // Касание при открытом переводе или выделении — просто закрываем.
            if textView.isSelectable || parent.isCardVisible {
                exitSelectionMode()
                clearHighlight()
                parent.onDismiss()
                return
            }
            guard let index = characterIndex(at: gesture.location(in: textView)),
                  let sentence = TextTools.sentenceRange(containing: index, in: text) else {
                parent.onDismiss()
                return
            }
            let anchor = highlight(sentence, isWord: false)
            let para = paragraph(around: sentence)
            parent.onSentence(SentenceTapInfo(
                text: TextTools.collapseWhitespace(text.substring(with: sentence)),
                paragraph: para.text,
                anchor: anchor))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let textView, !textView.isSelectable,
                  let index = characterIndex(at: gesture.location(in: textView)),
                  let range = TextTools.wordRange(at: index, in: text) else { return }
            let anchor = highlight(range, isWord: true)
            emitWord(range: range, anchor: anchor)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let textView,
                  let index = characterIndex(at: gesture.location(in: textView)) else { return }
            let range = TextTools.wordRange(at: index, in: text) ?? NSRange(location: index, length: 1)
            clearHighlight()
            if parent.isCardVisible {
                parent.onDismiss()
                wasCardVisible = false   // не сбрасывать только что начатое выделение
            }
            textView.isSelectable = true
            textView.becomeFirstResponder()
            lastEmittedSelection = nil
            textView.selectedRange = range
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        private func emitWord(range: NSRange, anchor: CGRect) {
            let para = paragraph(around: range)
            let local = NSRange(location: range.location - para.range.location, length: range.length)
            parent.onWord(WordTapInfo(word: text.substring(with: range), paragraph: para.text,
                                      range: local, anchor: anchor))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        // MARK: Selection → перевод

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isMutating, textView.isSelectable else { return }
            selectionTask?.cancel()
            let range = textView.selectedRange
            guard range.length > 0 else { return }
            selectionTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                self?.emitSelection(range)
            }
        }

        private func emitSelection(_ range: NSRange, force: Bool = false) {
            guard let textView, textView.isSelectable, range.length > 0, NSMaxRange(range) <= text.length else { return }
            guard force || (textView.selectedRange == range && range != lastEmittedSelection) else { return }
            lastEmittedSelection = range

            let raw = text.substring(with: range)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.rangeOfCharacter(from: .letters) != nil else { return }
            let anchor = screenRect(lineRects(for: range))

            if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil {
                let offset = (raw as NSString).range(of: trimmed).location
                let wordRange = NSRange(location: range.location + (offset == NSNotFound ? 0 : offset),
                                        length: (trimmed as NSString).length)
                emitWord(range: wordRange, anchor: anchor)
            } else {
                let para = paragraph(around: range)
                parent.onSentence(SentenceTapInfo(text: TextTools.collapseWhitespace(trimmed),
                                                  paragraph: para.text, anchor: anchor))
            }
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            let translate = UIAction(title: "Перевести", image: UIImage(systemName: "character.bubble")) { [weak self] _ in
                self?.emitSelection(range, force: true)
            }
            let speak = UIAction(title: "Озвучить", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
                guard let self, NSMaxRange(range) <= self.text.length else { return }
                Speaker.shared.speak(self.text.substring(with: range))
            }
            return UIMenu(children: [translate, speak] + suggestedActions)
        }

        // MARK: Scroll: прогресс и меню чтения

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            if parent.isCardVisible {
                clearHighlight()
                parent.onDismiss()
                wasCardVisible = false
                if textView?.isSelectable == true { lastEmittedSelection = nil }
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let y = scrollView.contentOffset.y
            let delta = y - lastOffsetY
            lastOffsetY = y
            guard scrollView.isDragging || scrollView.isDecelerating else { return }
            if delta > 8, y > 60, chromeVisible {
                chromeVisible = false
                parent.onChrome(false)
            } else if delta < -8, !chromeVisible {
                chromeVisible = true
                parent.onChrome(true)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scrollEnded() }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { scrollEnded() }
        }

        private func scrollEnded() {
            parent.onProgress(currentFraction())
            if let textView, textView.isSelectable, textView.selectedRange.length > 0 {
                emitSelection(textView.selectedRange, force: true)
            }
        }
    }
}

/// Текст удобной ширины на iPad и в ландшафте.
final class ReaderUITextView: UITextView {
    override func layoutSubviews() {
        super.layoutSubviews()
        let horizontal = max(22, (bounds.width - 720) / 2)
        if abs(textContainerInset.left - horizontal) > 0.5 {
            textContainerInset.left = horizontal
            textContainerInset.right = horizontal
        }
    }
}
