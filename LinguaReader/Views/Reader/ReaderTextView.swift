import SwiftUI
import UIKit

struct WordTapInfo {
    let word: String
    let paragraph: String
    let range: NSRange   // диапазон слова внутри paragraph
}

struct SelectionInfo {
    let text: String
}

/// UITextView с книжной вёрсткой:
/// • тап по слову → перевод слова;
/// • выделение фрагмента → автоматический перевод через ~0,5 с;
/// • пункт «Перевести» в системном меню выделения.
struct ReaderTextView: UIViewRepresentable {
    let chapter: Chapter
    let style: ReaderStyle
    let vocabulary: Set<String>
    let initialProgress: Double
    let isCardVisible: Bool
    var onWordTap: (WordTapInfo) -> Void
    var onSelection: (SelectionInfo) -> Void
    var onTapEmpty: () -> Void
    var onProgress: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> ReaderUITextView {
        let textView = ReaderUITextView(usingTextLayoutManager: false)
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 22, bottom: 180, right: 22)
        textView.textContainer.lineFragmentPadding = 0
        textView.alwaysBounceVertical = true
        textView.dataDetectorTypes = []
        textView.layoutManager.allowsNonContiguousLayout = false
        textView.delegate = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        textView.addGestureRecognizer(tap)

        context.coordinator.textView = textView
        return textView
    }

    func updateUIView(_ textView: ReaderUITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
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
            coordinator.clearSelection()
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

        private var text: NSString = ""
        private var highlighted: NSRange?
        private var isMutating = false
        private var selectionTask: Task<Void, Never>?
        private var lastEmittedSelection: NSRange?

        init(parent: ReaderTextView) { self.parent = parent }

        // MARK: Rendering

        func render(chapter: Chapter, style: ReaderStyle, vocabulary: Set<String>, restoreTo fraction: Double) {
            guard let textView else { return }
            isMutating = true
            highlighted = nil
            let attributed = ReaderTextBuilder.build(chapter: chapter, style: style, vocabulary: vocabulary)
            text = attributed.string as NSString
            textView.attributedText = attributed
            textView.selectedRange = NSRange(location: 0, length: 0)
            isMutating = false

            Task { @MainActor [weak textView] in
                guard let textView else { return }
                textView.layoutManager.ensureLayout(for: textView.textContainer)
                textView.layoutIfNeeded()
                let minY = -textView.adjustedContentInset.top
                let maxY = max(minY, textView.contentSize.height + textView.adjustedContentInset.bottom - textView.bounds.height)
                textView.setContentOffset(CGPoint(x: 0, y: minY + CGFloat(fraction) * (maxY - minY)), animated: false)
            }
        }

        func currentFraction() -> Double {
            guard let textView else { return 0 }
            let minY = -textView.adjustedContentInset.top
            let maxY = textView.contentSize.height + textView.adjustedContentInset.bottom - textView.bounds.height
            guard maxY > minY else { return 0 }
            return Double(min(max((textView.contentOffset.y - minY) / (maxY - minY), 0), 1))
        }

        // MARK: Highlight

        private func setHighlight(_ range: NSRange) {
            guard let storage = textView?.textStorage, NSMaxRange(range) <= storage.length else { return }
            isMutating = true
            storage.beginEditing()
            if let old = highlighted, NSMaxRange(old) <= storage.length {
                storage.removeAttribute(.backgroundColor, range: old)
            }
            storage.addAttribute(.backgroundColor, value: parent.style.theme.highlight, range: range)
            storage.endEditing()
            isMutating = false
            highlighted = range
        }

        func clearHighlight() {
            guard let range = highlighted, let storage = textView?.textStorage else { return }
            isMutating = true
            if NSMaxRange(range) <= storage.length {
                storage.removeAttribute(.backgroundColor, range: range)
            }
            isMutating = false
            highlighted = nil
        }

        func clearSelection() {
            guard let textView, textView.selectedRange.length > 0 else { return }
            isMutating = true
            textView.selectedRange = NSRange(location: textView.selectedRange.location, length: 0)
            isMutating = false
            lastEmittedSelection = nil
        }

        // MARK: Tap on word

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let textView else { return }
            if textView.selectedRange.length > 0 {
                clearSelection()
                parent.onTapEmpty()
                return
            }

            let point = gesture.location(in: textView)
            let forward = UITextDirection(rawValue: UITextStorageDirection.forward.rawValue)
            let backward = UITextDirection(rawValue: UITextStorageDirection.backward.rawValue)
            guard let position = textView.closestPosition(to: point),
                  let wordRange = textView.tokenizer.rangeEnclosingPosition(position, with: .word, inDirection: forward)
                    ?? textView.tokenizer.rangeEnclosingPosition(position, with: .word, inDirection: backward)
            else {
                parent.onTapEmpty()
                return
            }

            // Убедимся, что палец действительно попал в слово, а не в поле.
            let rect = textView.firstRect(for: wordRange)
            guard rect.insetBy(dx: -8, dy: -8).contains(point) else {
                parent.onTapEmpty()
                return
            }

            let location = textView.offset(from: textView.beginningOfDocument, to: wordRange.start)
            let length = textView.offset(from: wordRange.start, to: wordRange.end)
            let range = NSRange(location: location, length: length)
            guard NSMaxRange(range) <= text.length else { return }
            let word = text.substring(with: range)
            guard word.rangeOfCharacter(from: .letters) != nil else {
                parent.onTapEmpty()
                return
            }

            setHighlight(range)
            emitWord(range: range)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        private func emitWord(range: NSRange) {
            let paragraphRange = text.paragraphRange(for: range)
            var paragraph = text.substring(with: paragraphRange)
            if paragraph.hasSuffix("\n") { paragraph.removeLast() }
            let local = NSRange(location: range.location - paragraphRange.location, length: range.length)
            parent.onWordTap(WordTapInfo(word: text.substring(with: range), paragraph: paragraph, range: local))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        // MARK: Selection → auto translate

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isMutating else { return }
            selectionTask?.cancel()
            let range = textView.selectedRange
            guard range.length > 0 else {
                lastEmittedSelection = nil
                return
            }
            selectionTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                self?.emitSelection(range)
            }
        }

        private func emitSelection(_ range: NSRange, force: Bool = false) {
            guard let textView, NSMaxRange(range) <= text.length else { return }
            guard force || (textView.selectedRange == range && range != lastEmittedSelection) else { return }
            lastEmittedSelection = range

            let raw = text.substring(with: range)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.rangeOfCharacter(from: .letters) != nil else { return }

            if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil {
                // Выделено одно слово — показываем словарную карточку.
                let offset = (raw as NSString).range(of: trimmed).location
                let wordRange = NSRange(location: range.location + (offset == NSNotFound ? 0 : offset),
                                        length: (trimmed as NSString).length)
                clearHighlight()
                emitWord(range: wordRange)
            } else {
                clearHighlight()
                let collapsed = trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                parent.onSelection(SelectionInfo(text: collapsed))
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

        // MARK: Progress

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            parent.onProgress(currentFraction())
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { parent.onProgress(currentFraction()) }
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
