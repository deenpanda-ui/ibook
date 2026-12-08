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

/// Книжные страницы, которые листаются вбок.
/// • одно касание — перевод предложения (или слова — по настройке);
/// • двойное касание — перевод слова (или предложения);
/// • долгое нажатие — выделение текста;
/// • свайп вниз — меню чтения, свайп вверх — скрыть его;
/// • свайп вбок на последней/первой странице — следующая/предыдущая глава.
struct ReaderTextView: UIViewRepresentable {
    let chapter: Chapter
    let style: ReaderStyle
    let vocabulary: Set<String>
    let initialProgress: Double
    let isCardVisible: Bool
    let menuVisible: Bool
    let tapTranslatesSentence: Bool
    var onWord: (WordTapInfo) -> Void
    var onSentence: (SentenceTapInfo) -> Void
    var onDismiss: () -> Void
    var onPage: (_ page: Int, _ total: Int) -> Void
    var onMenu: (Bool) -> Void
    var onNextChapter: () -> Void
    var onPreviousChapter: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PagedTextView {
        let view = PagedTextView()
        view.coordinator = context.coordinator
        context.coordinator.view = view
        view.setupGestures(target: context.coordinator)
        return view
    }

    func updateUIView(_ view: PagedTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        let key = Coordinator.RenderKey(chapterID: chapter.id, style: style, vocabularyHash: vocabulary.hashValue)
        if coordinator.renderKey != key {
            let sameChapter = coordinator.renderKey?.chapterID == chapter.id
            let fraction = sameChapter ? view.currentFraction : initialProgress
            coordinator.renderKey = key
            coordinator.clearHighlight()
            coordinator.exitSelectionMode()
            let attributed = ReaderTextBuilder.build(chapter: chapter, style: style, vocabulary: vocabulary)
            view.setContent(attributed, style: style, restoreTo: fraction)
        }

        if coordinator.wasCardVisible && !isCardVisible {
            coordinator.clearHighlight()
            coordinator.exitSelectionMode()
        }
        coordinator.wasCardVisible = isCardVisible
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        struct RenderKey: Hashable {
            var chapterID: UUID
            var style: ReaderStyle
            var vocabularyHash: Int
        }

        var parent: ReaderTextView
        weak var view: PagedTextView?
        var renderKey: RenderKey?
        var wasCardVisible = false

        private var recolored: (range: NSRange, color: UIColor)?
        private var isMutating = false
        private var selectionTask: Task<Void, Never>?
        private var lastEmittedSelection: NSRange?

        init(parent: ReaderTextView) { self.parent = parent }

        private var theme: ReaderTheme { parent.style.theme }
        private var text: NSString { view?.storage.string as NSString? ?? "" }

        // MARK: Geometry

        private func paragraph(around range: NSRange) -> (text: String, range: NSRange) {
            let paragraphRange = text.paragraphRange(for: range)
            var result = text.substring(with: paragraphRange)
            if result.hasSuffix("\n") { result.removeLast() }
            return (result, paragraphRange)
        }

        // MARK: Highlight

        private func highlight(_ range: NSRange, isWord: Bool) -> CGRect {
            guard let view else { return .zero }
            clearHighlight()
            let rects = view.lineRects(for: range)
            let path = UIBezierPath()
            for rect in rects {
                path.append(UIBezierPath(roundedRect: rect, cornerRadius: isWord ? 8 : 6))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.highlightLayer.path = path.cgPath
            view.highlightLayer.fillColor = (isWord ? theme.accent : theme.highlight).cgColor
            CATransaction.commit()

            if isWord, NSMaxRange(range) <= view.storage.length {
                let original = view.storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? UIColor ?? theme.text
                isMutating = true
                view.storage.addAttribute(.foregroundColor, value: theme.highlightedWordText, range: range)
                isMutating = false
                recolored = (range, original)
            }
            return view.screenRect(rects)
        }

        func clearHighlight() {
            guard let view else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.highlightLayer.path = nil
            CATransaction.commit()
            if let recolored, NSMaxRange(recolored.range) <= view.storage.length {
                isMutating = true
                view.storage.addAttribute(.foregroundColor, value: recolored.color, range: recolored.range)
                isMutating = false
            }
            recolored = nil
        }

        // MARK: Selection mode

        func exitSelectionMode() {
            selectionTask?.cancel()
            lastEmittedSelection = nil
            guard let view else { return }
            isMutating = true
            for page in view.pages where page.isSelectable {
                page.selectedRange = NSRange(location: 0, length: 0)
                page.isSelectable = false
                page.resignFirstResponder()
            }
            isMutating = false
        }

        private var isSelecting: Bool { view?.pages.contains(where: \.isSelectable) ?? false }

        // MARK: Gestures

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let view else { return }
            if parent.menuVisible {
                parent.onMenu(false)
                return
            }
            if isSelecting || parent.isCardVisible {
                exitSelectionMode()
                clearHighlight()
                parent.onDismiss()
                return
            }
            if parent.tapTranslatesSentence {
                translateSentence(at: gesture.location(in: view.scrollView))
            } else {
                translateWord(at: gesture.location(in: view.scrollView))
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let view, !isSelecting else { return }
            if parent.menuVisible { parent.onMenu(false) }
            if parent.tapTranslatesSentence {
                translateWord(at: gesture.location(in: view.scrollView))
            } else {
                translateSentence(at: gesture.location(in: view.scrollView))
            }
        }

        private func translateSentence(at point: CGPoint) {
            guard let view, let index = view.characterIndex(at: point),
                  let sentence = TextTools.sentenceRange(containing: index, in: text) else {
                parent.onDismiss()
                return
            }
            let anchor = highlight(sentence, isWord: false)
            let para = paragraph(around: sentence)
            parent.onSentence(SentenceTapInfo(text: TextTools.collapseWhitespace(text.substring(with: sentence)),
                                              paragraph: para.text, anchor: anchor))
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        private func translateWord(at point: CGPoint) {
            guard let view, let index = view.characterIndex(at: point),
                  let range = TextTools.wordRange(at: index, in: text) else {
                parent.onDismiss()
                return
            }
            let anchor = highlight(range, isWord: true)
            emitWord(range: range, anchor: anchor)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view else { return }
            let point = gesture.location(in: view.scrollView)
            guard let index = view.characterIndex(at: point), let page = view.page(at: point) else { return }
            let range = TextTools.wordRange(at: index, in: text) ?? NSRange(location: index, length: 1)
            clearHighlight()
            exitSelectionMode()
            if parent.isCardVisible {
                parent.onDismiss()
                wasCardVisible = false
            }
            page.isSelectable = true
            page.becomeFirstResponder()
            lastEmittedSelection = nil
            page.selectedRange = range
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        @objc func handleSwipeDown(_ gesture: UISwipeGestureRecognizer) {
            guard !isSelecting else { return }
            if parent.isCardVisible { clearHighlight(); parent.onDismiss() }
            parent.onMenu(true)
        }

        @objc func handleSwipeUp(_ gesture: UISwipeGestureRecognizer) {
            if parent.menuVisible { parent.onMenu(false) }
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
            selectionTask = Task { [weak self, weak textView] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let textView else { return }
                self?.emitSelection(range, in: textView)
            }
        }

        private func emitSelection(_ range: NSRange, in textView: UITextView, force: Bool = false) {
            guard let view, textView.isSelectable, range.length > 0, NSMaxRange(range) <= text.length else { return }
            guard force || (textView.selectedRange == range && range != lastEmittedSelection) else { return }
            lastEmittedSelection = range

            let raw = text.substring(with: range)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.rangeOfCharacter(from: .letters) != nil else { return }
            let anchor = view.screenRect(view.lineRects(for: range))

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
            let translate = UIAction(title: "Перевести", image: UIImage(systemName: "character.bubble")) { [weak self, weak textView] _ in
                guard let textView else { return }
                self?.emitSelection(range, in: textView, force: true)
            }
            let speak = UIAction(title: "Озвучить", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
                guard let self, NSMaxRange(range) <= self.text.length else { return }
                Speaker.shared.speak(self.text.substring(with: range))
            }
            return UIMenu(children: [translate, speak] + suggestedActions)
        }

        // MARK: Pages

        func scrollWillBegin() {
            if parent.isCardVisible {
                clearHighlight()
                parent.onDismiss()
                wasCardVisible = false
            }
            if isSelecting { exitSelectionMode() }
        }

        func pageChanged(_ page: Int, total: Int) {
            // Не меняем состояние SwiftUI прямо во время обновления вида.
            Task { @MainActor [weak self] in self?.parent.onPage(page, total) }
        }

        func requestNextChapter() { parent.onNextChapter() }
        func requestPreviousChapter() { parent.onPreviousChapter() }
    }
}

// MARK: - Постраничный вид

/// Горизонтальная лента страниц: один текст, разбитый TextKit на контейнеры размером со страницу.
final class PagedTextView: UIView, UIScrollViewDelegate {
    let scrollView = UIScrollView()
    let storage = NSTextStorage()
    let layoutManager = NSLayoutManager()
    let highlightLayer = CAShapeLayer()
    private(set) var pages: [UITextView] = []
    weak var coordinator: ReaderTextView.Coordinator?

    private var style: ReaderStyle?
    private var pendingFraction: Double = 0
    private var laidOutSize: CGSize = .zero
    private var currentPage = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        storage.addLayoutManager(layoutManager)
        layoutManager.allowsNonContiguousLayout = false

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self
        scrollView.layer.insertSublayer(highlightLayer, at: 0)
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setupGestures(target: ReaderTextView.Coordinator) {
        let doubleTap = UITapGestureRecognizer(target: target, action: #selector(ReaderTextView.Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: target, action: #selector(ReaderTextView.Coordinator.handleSingleTap(_:)))
        singleTap.require(toFail: doubleTap)
        let longPress = UILongPressGestureRecognizer(target: target, action: #selector(ReaderTextView.Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.4
        let swipeDown = UISwipeGestureRecognizer(target: target, action: #selector(ReaderTextView.Coordinator.handleSwipeDown(_:)))
        swipeDown.direction = .down
        let swipeUp = UISwipeGestureRecognizer(target: target, action: #selector(ReaderTextView.Coordinator.handleSwipeUp(_:)))
        swipeUp.direction = .up
        for gesture in [doubleTap, singleTap, longPress, swipeDown, swipeUp] as [UIGestureRecognizer] {
            gesture.delegate = target
            scrollView.addGestureRecognizer(gesture)
        }
    }

    // MARK: Content

    func setContent(_ attributed: NSAttributedString, style: ReaderStyle, restoreTo fraction: Double) {
        self.style = style
        storage.setAttributedString(attributed)
        pendingFraction = fraction
        laidOutSize = .zero
        setNeedsLayout()
        layoutIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        laidOutSize = .zero   // отступы зависят от safe area окна
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        guard style != nil, bounds.width > 0, bounds.height > 0 else { return }
        if laidOutSize != bounds.size {
            let fraction = pages.isEmpty || laidOutSize == .zero && pendingFraction >= 0 ? pendingFraction : currentFraction
            pendingFraction = -1
            paginate()
            scrollTo(fraction: fraction)
        }
    }

    private var pageInsets: UIEdgeInsets {
        let side = style?.sideMargin ?? 25
        let vertical = style?.verticalMargin ?? 20
        let safe = window?.safeAreaInsets ?? .zero
        // Широкие экраны: ограничиваем длину строки.
        let extra = max(0, (bounds.width - 2 * side - 680) / 2)
        return UIEdgeInsets(top: safe.top + vertical + 8, left: side + extra,
                            bottom: safe.bottom + vertical + 28, right: side + extra)
    }

    private func paginate() {
        laidOutSize = bounds.size
        pages.forEach { $0.removeFromSuperview() }
        pages.removeAll()
        while !layoutManager.textContainers.isEmpty {
            layoutManager.removeTextContainer(at: 0)
        }
        highlightLayer.path = nil

        let insets = pageInsets
        let pageSize = CGSize(width: bounds.width - insets.left - insets.right,
                              height: bounds.height - insets.top - insets.bottom)
        guard pageSize.width > 50, pageSize.height > 50 else { return }

        var index = 0
        while index < 3000 {
            let container = NSTextContainer(size: pageSize)
            container.lineFragmentPadding = 0
            layoutManager.addTextContainer(container)
            let page = UITextView(frame: CGRect(x: CGFloat(index) * bounds.width + insets.left, y: insets.top,
                                                width: pageSize.width, height: pageSize.height),
                                  textContainer: container)
            page.isEditable = false
            page.isSelectable = false
            page.isScrollEnabled = false
            page.backgroundColor = .clear
            page.textContainerInset = .zero
            page.dataDetectorTypes = []
            page.tintColor = style?.theme.accent
            page.delegate = coordinator
            scrollView.addSubview(page)
            pages.append(page)
            index += 1

            let glyphs = layoutManager.glyphRange(for: container)
            if NSMaxRange(glyphs) >= layoutManager.numberOfGlyphs || glyphs.length == 0 { break }
        }
        scrollView.contentSize = CGSize(width: bounds.width * CGFloat(max(pages.count, 1)), height: bounds.height)
    }

    // MARK: Navigation

    var pageCount: Int { max(pages.count, 1) }

    var currentFraction: Double {
        guard pages.count > 1 else { return 0 }
        return Double(currentPage) / Double(pages.count - 1)
    }

    func scrollTo(fraction: Double) {
        let fraction = max(0, fraction)
        let page = pages.count > 1 ? Int((fraction * Double(pages.count - 1)).rounded()) : 0
        scrollTo(page: page)
    }

    func scrollTo(page: Int) {
        let clamped = min(max(page, 0), pageCount - 1)
        scrollView.setContentOffset(CGPoint(x: CGFloat(clamped) * bounds.width, y: 0), animated: false)
        currentPage = clamped
        coordinator?.pageChanged(clamped, total: pageCount)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        coordinator?.scrollWillBegin()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let width = bounds.width
        guard width > 0 else { return }
        let maxX = CGFloat(pageCount - 1) * width
        let x = scrollView.contentOffset.x
        // Перелистывание за край главы.
        if currentPage == pageCount - 1 && (x > maxX + 50 || (velocity.x > 0.6 && x >= maxX)) {
            coordinator?.requestNextChapter()
        } else if currentPage == 0 && (x < -50 || (velocity.x < -0.6 && x <= 0)) {
            coordinator?.requestPreviousChapter()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { updateCurrentPage() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { updateCurrentPage() }
    }

    private func updateCurrentPage() {
        guard bounds.width > 0 else { return }
        let page = min(max(Int((scrollView.contentOffset.x / bounds.width).rounded()), 0), pageCount - 1)
        if page != currentPage {
            currentPage = page
            coordinator?.pageChanged(page, total: pageCount)
        }
    }

    // MARK: Hit testing & geometry

    func page(at point: CGPoint) -> UITextView? {
        guard bounds.width > 0 else { return nil }
        let index = Int(point.x / bounds.width)
        return pages.indices.contains(index) ? pages[index] : nil
    }

    /// Индекс символа под пальцем (точка — в координатах scrollView).
    func characterIndex(at point: CGPoint) -> Int? {
        guard let page = page(at: point) else { return nil }
        let local = scrollView.convert(point, to: page)
        let container = page.textContainer
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: local, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard glyphRect.insetBy(dx: -6, dy: -4).contains(local) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return index < storage.length ? index : nil
    }

    /// Прямоугольники строк диапазона (в координатах scrollView), по высоте шрифта.
    func lineRects(for range: NSRange) -> [CGRect] {
        guard NSMaxRange(range) <= storage.length, let style else { return [] }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let fontHeight = style.fontSize * 1.32
        var rects: [CGRect] = []
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { [weak self] _, usedRect, container, lineGlyphs, _ in
            guard let self else { return }
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard part.length > 0,
                  let page = self.pages.first(where: { $0.textContainer === container }) else { return }
            let bounds = self.layoutManager.boundingRect(forGlyphRange: part, in: container)
            let height = min(usedRect.height, fontHeight)
            let rect = CGRect(x: bounds.minX - 4, y: usedRect.maxY - height - 1,
                              width: bounds.width + 8, height: height + 3)
            rects.append(rect.offsetBy(dx: page.frame.minX, dy: page.frame.minY))
        }
        return rects
    }

    /// Место на экране — только по видимой странице (предложение может продолжаться на следующей).
    func screenRect(_ rects: [CGRect]) -> CGRect {
        let visible = rects.filter { $0.intersects(scrollView.bounds) }
        let union = (visible.isEmpty ? rects : visible).reduce(CGRect.null) { $0.union($1) }
        return union.isNull ? .zero : scrollView.convert(union, to: nil)
    }
}
