import UIKit
import SwiftUI
import CoreMotion
import AVFoundation
import MediaPlayer

// MARK: - Одна страница

final class PageViewController: UIViewController {
    let chapter: Int
    let page: Int
    private let pages: ChapterPages      // держит вёрстку главы, пока страница на экране
    private let textView: UITextView
    private let pageStorage: NSTextStorage   // своя копия текста страницы: у каждой страницы отдельная вёрстка,
                                             // иначе после перелистывания выделение текста работает через раз
    private let numberLabel = UILabel()
    private let insets: UIEdgeInsets
    private let pageSize: CGSize

    init(chapter: Int, page: Int, pages: ChapterPages, insets: UIEdgeInsets, pageSize: CGSize,
         settings: ReaderSettings, pageNumber: String, delegate: UITextViewDelegate?) {
        self.chapter = chapter
        self.page = page
        self.pages = pages
        self.insets = insets
        self.pageSize = pageSize
        let r = pages.ranges[min(page, pages.ranges.count - 1)]
        let sub = NSMutableAttributedString(attributedString: pages.storage.attributedSubstring(from: r))
        // страница начинается посреди абзаца — у первой строки не должно быть красной строки и отступа сверху
        let chapterText = pages.storage.string as NSString
        if r.location > 0, chapterText.character(at: r.location - 1) != 10, sub.length > 0 {
            let firstPara = (sub.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
            sub.enumerateAttribute(.paragraphStyle, in: firstPara) { v, rr, _ in
                guard let ps = (v as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
                ps.firstLineHeadIndent = ps.headIndent
                ps.paragraphSpacingBefore = 0
                sub.addAttribute(.paragraphStyle, value: ps, range: rr)
            }
        }
        // слово переносится на следующую страницу — дефис в конце, как было в общей вёрстке
        let end = NSMaxRange(r)
        if end < chapterText.length, end > 0, sub.length > 0,
           let a = UnicodeScalar(chapterText.character(at: end - 1)), CharacterSet.letters.contains(a),
           let b = UnicodeScalar(chapterText.character(at: end)), CharacterSet.letters.contains(b) {
            let attrs = sub.attributes(at: sub.length - 1, effectiveRange: nil)
            sub.append(NSAttributedString(string: "-", attributes: attrs))
        }
        pageStorage = NSTextStorage(attributedString: sub)
        let lm = NSLayoutManager()
        lm.usesFontLeading = true
        pageStorage.addLayoutManager(lm)
        let container = NSTextContainer(size: CGSize(width: pageSize.width, height: pageSize.height + 400))
        container.lineFragmentPadding = 0
        lm.addTextContainer(container)
        textView = UITextView(frame: CGRect(origin: .zero, size: CGSize(width: pageSize.width, height: pageSize.height + 400)),
                              textContainer: container)
        textView.tag = r.location        // начало страницы в главе — для «Выделить больше»
        super.init(nibName: nil, bundle: nil)
        view.backgroundColor = settings.theme.background
        if let img = settings.theme.image {
            let bg = UIImageView(image: img)
            bg.contentMode = .scaleToFill
            bg.frame = view.bounds
            bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(bg)
        }
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.tintColor = UIColor(red: 0.30, green: 0.66, blue: 0.36, alpha: 1)   // зелёное выделение
        textView.delegate = delegate
        view.addSubview(textView)
        numberLabel.text = pageNumber
        numberLabel.adjustsFontSizeToFitWidth = true
        numberLabel.font = Typesetter.font(size: 13, bold: false, italic: false)
        numberLabel.textColor = settings.theme.text.withAlphaComponent(0.55)
        numberLabel.textAlignment = .center
        view.addSubview(numberLabel)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setNumber(_ s: String) { numberLabel.text = s }

    /// Картинка из книги под точкой касания (точка — в координатах view страницы)
    func image(at point: CGPoint) -> UIImage? {
        let p = CGPoint(x: point.x - textView.frame.minX, y: point.y - textView.frame.minY)
        let lm = textView.layoutManager, tc = textView.textContainer
        guard lm.numberOfGlyphs > 0 else { return nil }
        let g = lm.glyphIndex(for: p, in: tc)
        let ci = lm.characterIndexForGlyph(at: g)
        guard ci < pageStorage.length,
              let att = pageStorage.attribute(.attachment, at: ci, effectiveRange: nil) as? NSTextAttachment,
              let img = att.image else { return nil }
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -8, dy: -8)
        return rect.contains(p) ? img : nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // двойной тап по тексту не выделяет слово (выделение — долгим нажатием)
        func off(_ v: UIView) {
            for g in v.gestureRecognizers ?? [] {
                if let t = g as? UITapGestureRecognizer, t.numberOfTapsRequired >= 2 { t.isEnabled = false }
            }
            v.subviews.forEach(off)
        }
        off(textView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        textView.frame = CGRect(x: insets.left, y: insets.top, width: pageSize.width, height: pageSize.height + 6)
        textView.layoutManager.ensureLayout(for: textView.textContainer)   // вёрстка заранее, не во время загиба
        // номер страницы — у самого низа экрана, над полоской «домой»
        let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        let textBottom = insets.top + pageSize.height
        let y = max(textBottom + 1, view.bounds.height - max(safeBottom, 12) * 0.5 - 14)
        numberLabel.frame = CGRect(x: insets.left + 60, y: min(y, view.bounds.height - 16), width: max(40, view.bounds.width - insets.left - insets.right - 120), height: 18)
    }
}

// MARK: - Читалка

final class ReaderViewController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate,
                                  UITextViewDelegate, UIGestureRecognizerDelegate, UIAdaptivePresentationControllerDelegate {
    private var book: Book
    private let content: BookContent
    private var settings = ReaderSettings.load()
    private var pageVC: UIPageViewController!
    private var chapters: [Int: ChapterPages] = [:]
    private var pageCache: [String: PageViewController] = [:]
    private var laidOutSize: CGSize = .zero
    private var current: (chapter: Int, page: Int) = (0, 0)
    private var chromeHidden = true
    private let progressLabel = UILabel()
    private var backButton = UIButton()
    private var tocButton = UIButton()
    private var settingsButton = UIButton()
    private var chromeButtons: [UIButton] { [backButton, tocButton] }
    private let brightness = BrightnessSlider()
    private var chromeViews: [UIView] { [backButton, tocButton, brightness] }   // «Аа» — внутри меню оглавления
    // общий счёт страниц по всей книге: число страниц в каждой главе (считается постепенно)
    private var pageCounts: [Int?] = []
    private var countingKey = ""
    private let slider = UISlider()
    private let timer: ReadingTimer
    private let sideTap = UITapGestureRecognizer()
    private var turning = false
    private var pendingTurns = 0
    private var turnStarted = Date.distantPast
    private var userCurling = false                       // страницу сейчас тянут пальцем
    private var lastSideTap = Date.distantPast
    private var sideTouchStart = Date()
    private var centerTouchStart = Date()
    private var panTouchStart = Date()
    private var centerTapRecognizer: UITapGestureRecognizer?
    private weak var selectingTextView: UITextView?           // где сейчас выделен текст

    init(book: Book, content: BookContent) {
        var book = book
        // FB2 с огромными главами теперь делится на части — один раз переводим место чтения и закладки
        if let fb = content as? Fb2Book, fb.splitMap.count != Set(fb.splitMap.map { $0.old }).count {
            let key = "fb2split.v1." + book.id.uuidString
            if !UserDefaults.standard.bool(forKey: key), var fresh = Store.shared.book(book.id) {
                let pos = fb.convertOldPosition(chapter: fresh.chapter, offset: fresh.offset)
                fresh.chapter = pos.chapter
                fresh.offset = pos.offset
                fresh.bookmarks = fresh.bookmarks?.map { bm in
                    var bm = bm
                    let p = fb.convertOldPosition(chapter: bm.chapter, offset: bm.offset)
                    bm.chapter = p.chapter; bm.offset = p.offset
                    return bm
                }
                Store.shared.update(fresh)
                book = fresh
                Diagnostics.log("книга разделена на части: \(fb.splitMap.count) глав, место чтения перенесено")
            }
            UserDefaults.standard.set(true, forKey: key)
        }
        self.book = book
        self.content = content
        self.timer = ReadingTimer(bookID: book.id, startProgress: book.progress)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: жизненный цикл
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = settings.theme.background
        pageVC = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal,
                                      options: [.spineLocation: NSNumber(value: UIPageViewController.SpineLocation.min.rawValue)])
        pageVC.dataSource = self
        pageVC.delegate = self
        pageVC.isDoubleSided = false
        addChild(pageVC)
        view.addSubview(pageVC.view)
        pageVC.view.frame = view.bounds
        pageVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pageVC.didMove(toParent: self)

        let tap = UITapGestureRecognizer(target: self, action: #selector(centerTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        centerTapRecognizer = tap
        // свои тапы не должны «отменять» касание у текста: иначе выделение, сделанное долгим
        // нажатием, сбрасывается в момент, когда палец отпускают
        for g in [tap, sideTap] {
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delaysTouchesEnded = false
        }
        // свайп перелистывания не должен перехватывать выделение текста
        for g in pageVC.gestureRecognizers where g is UIPanGestureRecognizer { g.delegate = self }
        sideTap.addTarget(self, action: #selector(sideTapped(_:)))
        sideTap.delegate = self
        view.addGestureRecognizer(sideTap)
        applyTapZones()

        // кнопки — по бокам от Dynamic Island, вместо часов, батареи и сети
        let tint = settings.theme.isDark ? UIColor(white: 0.85, alpha: 1) : UIColor.black   // на тёмных фонах — светлые значки
        func make(_ symbol: String, _ action: Selector) -> UIButton {
            var cfg = UIButton.Configuration.clearGlass()      // прозрачное стекло — страница видна сквозь кнопку
            cfg.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
            cfg.baseForegroundColor = tint
            cfg.cornerStyle = .capsule
            let b = UIButton(configuration: cfg)
            b.addTarget(self, action: action, for: .touchUpInside)
            b.alpha = 0
            b.isUserInteractionEnabled = false
            view.addSubview(b)
            return b
        }
        // яркость экрана — вертикальный ползунок в правом поле, появляется вместе с кнопками
        brightness.alpha = 0
        brightness.isUserInteractionEnabled = false
        brightness.addTarget(self, action: #selector(brightnessChanged), for: .valueChanged)
        brightness.onDragging = { [weak self] dragging in
            guard let self else { return }
            if dragging { self.chromeHideWork?.cancel() } else { self.setChrome(hidden: false) }   // отпустили — ещё 2 с на экране
        }
        view.addSubview(brightness)
        setupMicTab()
        backButton = make("chevron.backward", #selector(close))
        tocButton = make("list.bullet", #selector(showToc))
        progressLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        progressLabel.textColor = .secondaryLabel
        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.minimumTrackTintColor = UIColor(red: 0.30, green: 0.66, blue: 0.36, alpha: 1)
        slider.addTarget(self, action: #selector(sliderMoved), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderReleased), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        navigationController?.setNavigationBarHidden(true, animated: false)
        navigationController?.setToolbarHidden(true, animated: false)

        NotificationCenter.default.addObserver(self, selector: #selector(appBackground), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyVolumeKeys()
        timer.start()
        applyOrientation()
        Diagnostics.log("книга открыта: \(book.title)")
        let m = ReadingSpeed.measure(Store.shared.sessions)
        Diagnostics.log(String(format: "скорость: %.0f зн/мин по %d отрезкам (%.0f мин)", m.cpm, m.count, m.minutes))
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        volumePager.stop()
        timer.stop(progress: book.progress)
        savePosition()
        OrientationLock.set(.portrait, from: view.window)   // библиотека — всегда вертикально
    }
    /// В книге поворот разрешён, если не включено «Не поворачивать»
    private func applyOrientation() {
        guard let scene = view.window?.windowScene else { return }
        let mask: UIInterfaceOrientationMask
        if settings.lockOrientation {
            switch scene.effectiveGeometry.interfaceOrientation {
            case .landscapeLeft: mask = .landscapeLeft
            case .landscapeRight: mask = .landscapeRight
            default: mask = .portrait
            }
        } else { mask = .allButUpsideDown }
        OrientationLock.set(mask, from: view.window)
    }
    @objc private func appBackground() { volumePager.stop(); timer.pause(progress: book.progress); savePosition() }
    @objc private func appForeground() {
        timer.resume()
        resetTurning()          // после сворачивания анимация могла оборваться без сигнала
        applyVolumeKeys()
        userCurling = false
    }

    override var prefersStatusBarHidden: Bool { true }      // в чтении часы, батарея и сеть не показываются
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredStatusBarStyle: UIStatusBarStyle { settings.theme.isDark ? .lightContent : .darkContent }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutChromeButtons()
        let size = view.bounds.size
        guard size.width > 0, size != laidOutSize else { return }
        let firstLayout = laidOutSize == .zero
        laidOutSize = size
        let offset = firstLayout ? book.offset : currentOffset()
        let chapter = firstLayout ? min(max(0, book.chapter), max(0, content.chapterCount - 1)) : current.chapter
        relayout(goTo: chapter, offset: offset)
    }

    // MARK: вёрстка
    private var insets: UIEdgeInsets {
        let safe = view.window?.safeAreaInsets ?? view.safeAreaInsets
        return UIEdgeInsets(top: max(safe.top, 20) + settings.topInset, left: 26, bottom: max(16, max(safe.bottom, 12) + settings.bottomInset), right: 26)
    }
    private var pageSize: CGSize {
        let i = insets
        return CGSize(width: max(100, view.bounds.width - i.left - i.right), height: max(100, view.bounds.height - i.top - i.bottom))
    }
    private func pages(_ chapter: Int) -> ChapterPages {
        if let p = chapters[chapter] { return p }
        let text = Typesetter.build(content.blocks(chapter: chapter), settings: settings, pageSize: pageSize)
        let p = ChapterPages(text: text, pageSize: pageSize)
        chapters[chapter] = p
        // не держать в памяти далёкие главы
        for k in chapters.keys where abs(k - chapter) > 2 {
            chapters[k] = nil
            pageCache = pageCache.filter { !$0.key.hasPrefix("\(k)-") }
        }
        return p
    }
    private func pageController(_ chapter: Int, _ page: Int) -> PageViewController {
        let key = "\(chapter)-\(page)"
        if let vc = pageCache[key] { return vc }
        let p = pages(chapter)
        let vc = PageViewController(chapter: chapter, page: page, pages: p, insets: insets, pageSize: pageSize,
                                    settings: settings, pageNumber: numberText(chapter, page, p.count), delegate: self)
        pageCache[key] = vc
        return vc
    }
    // MARK: номера страниц по всей книге
    private func numberText(_ chapter: Int, _ page: Int, _ count: Int) -> String {
        guard let total = totalPages(), chapter < pageCounts.count else { return "" }   // пока не посчитано — без номера
        let before = pageCounts[0..<chapter].reduce(0) { $0 + ($1 ?? 0) }
        return "\(before + page + 1) из \(total)"
    }
    private func totalPages() -> Int? {
        guard !pageCounts.isEmpty, !pageCounts.contains(where: { $0 == nil }) else { return nil }
        return pageCounts.reduce(0) { $0 + ($1 ?? 0) }
    }
    /// Посчитать страницы всех глав — по одной главе за раз, не мешая листать; результат запоминается
    /// Объём книги в знаках — один раз, по главам в паузах чтения
    private func startCharCounting() {
        guard ReadingSpeed.chars(book.id) == nil else { return }
        countChars(from: 0, acc: 0)
    }
    private func countChars(from c: Int, acc: Int) {
        guard c < content.chapterCount else {
            ReadingSpeed.setChars(book.id, max(1, acc))
            Diagnostics.log("объём книги: \(acc) зн.")
            return
        }
        if turning || Date().timeIntervalSince(lastTouchStart) < 1.2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.countChars(from: c, acc: acc) }
            return
        }
        let n = chapters[c]?.text.string.length ?? content.blocks(chapter: c).reduce(0) { $0 + $1.plainText.count + 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.countChars(from: c + 1, acc: acc + n) }
    }

    private func startCounting() {
        startCharCounting()
        let s = settings, size = pageSize
        let key = "pc.\(book.id.uuidString).\(s.fontFamily).\(s.fontSize).\(s.lineSpacing).\(s.hyphenate).\(Int(size.width))x\(Int(size.height)).v2"
        countingKey = key
        let n = content.chapterCount
        if let saved = UserDefaults.standard.array(forKey: key) as? [Int], saved.count == n {
            pageCounts = saved
            refreshNumbers()
            return
        }
        pageCounts = Array(repeating: nil, count: n)
        for (c, p) in chapters { if c < n { pageCounts[c] = p.count } }
        countNext(key: key)
    }
    private func countNext(key: String) {
        guard key == countingKey else { return }               // настройки поменялись — старый счёт не нужен
        // считаем только в паузах: пока листаете — не мешаем анимации
        if turning || Date().timeIntervalSince(lastTouchStart) < 1.2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.countNext(key: key) }
            return
        }
        guard let c = pageCounts.firstIndex(where: { $0 == nil }) else {
            UserDefaults.standard.set(pageCounts.map { $0 ?? 0 }, forKey: key)
            refreshNumbers()
            return
        }
        if let p = chapters[c] { pageCounts[c] = p.count }
        else {
            let text = Typesetter.build(content.blocks(chapter: c), settings: settings, pageSize: pageSize)
            pageCounts[c] = ChapterPages(text: text, pageSize: pageSize).count
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.countNext(key: key) }
    }
    private func refreshNumbers() {
        for vc in pageCache.values {
            vc.setNumber(numberText(vc.chapter, vc.page, chapters[vc.chapter]?.count ?? 0))
        }
        if totalPages() != nil { pageChanged(turned: false) }
    }

    private func relayout(goTo chapter: Int, offset: Int) {
        chapters = [:]
        pageCache = [:]
        view.backgroundColor = settings.theme.background
        applyChromeColors()
        guard content.chapterCount > 0 else { return }
        let c = min(max(0, chapter), content.chapterCount - 1)
        let p = pages(c).page(containing: offset)
        countingKey = ""
        pageCounts = []
        Diagnostics.log("layout: view=\(view.bounds.size) insets=\(insets) page=\(pageSize) font=\(settings.fontFamily) \(settings.fontSize)")
        show(c, p, animated: false, forward: true)
        startCounting()
    }
    private func show(_ chapter: Int, _ page: Int, animated: Bool, forward: Bool) {
        let vc = pageController(chapter, page)
        pageVC.setViewControllers([vc], direction: forward ? .forward : .reverse, animated: animated)
        current = (chapter, page)
        pageChanged()
        preloadNeighbors()
    }
    private func currentOffset() -> Int {
        guard let p = chapters[current.chapter], current.page < p.ranges.count else { return book.offset }
        return p.ranges[current.page].location
    }

    // MARK: позиция и прогресс
    private func pageChanged(turned: Bool = true) {
        let p = pages(current.chapter)
        let chapterFraction = Double(current.page + 1) / Double(max(1, p.count))
        let total = Double(max(1, content.chapterCount))
        var progress = (Double(current.chapter) + chapterFraction) / total
        if let total = totalPages(), total > 0 {
            let before = pageCounts[0..<current.chapter].reduce(0) { $0 + ($1 ?? 0) }
            progress = Double(before + current.page + 1) / Double(total)
        }
        if current.chapter == content.chapterCount - 1 && current.page == p.count - 1 { progress = 1 }
        book.progress = min(1, max(0, progress))
        book.chapter = current.chapter
        book.offset = currentOffset()
        progressLabel.text = "\(Int((book.progress * 100).rounded())) %"
        progressLabel.sizeToFit()
        if !slider.isTracking { slider.value = Float(book.progress) }
        if turned { timer.activity(pageTurn: true) }
    }
    private func savePosition() {
        // берём свежую запись (там могут быть новые закладки) и меняем только место чтения
        guard var fresh = Store.shared.book(book.id) else { return }
        fresh.progress = book.progress
        fresh.chapter = book.chapter
        fresh.offset = book.offset
        fresh.lastOpenedAt = Date()
        // дошли до последней страницы — книга сама отмечается прочитанной (попадает в статистику)
        if book.progress >= 0.999, !fresh.isRead {
            fresh.isRead = true
            fresh.readAt = Date()
            Diagnostics.log("книга прочитана: \(fresh.title)")
        }
        Store.shared.update(fresh)
        book = fresh
    }
    private var currentRange: NSRange {
        guard let p = chapters[current.chapter], current.page < p.ranges.count else { return NSRange(location: 0, length: 0) }
        return p.ranges[current.page]
    }
    private func updateBookmarkIcon() {
        let r = currentRange
        let marked = (Store.shared.book(book.id)?.bookmarks ?? []).contains { $0.chapter == current.chapter && NSLocationInRange($0.offset, r) }
        _ = marked
    }
    @objc private func toggleBookmark() {
        let r = currentRange
        let text = (chapters[current.chapter]?.text.string.string ?? "") as NSString
        let snipRange = NSRange(location: r.location, length: min(140, max(0, min(r.length, text.length - r.location))))
        let snippet = text.length > 0 && snipRange.location < text.length ? text.substring(with: snipRange) : ""
        let added = Store.shared.toggleBookmark(bookID: book.id, chapter: current.chapter, range: r,
                                                snippet: snippet.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces))
        UIImpactFeedbackGenerator(style: added ? .medium : .light).impactOccurred()
        updateBookmarkIcon()
    }

    // MARK: перелистывание
    func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
        guard let v = vc as? PageViewController else { return nil }
        let p = pages(v.chapter)
        if v.page + 1 < p.count { return pageController(v.chapter, v.page + 1) }
        if v.chapter + 1 < content.chapterCount { return pageController(v.chapter + 1, 0) }
        return nil
    }
    func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
        guard let v = vc as? PageViewController else { return nil }
        if v.page > 0 { return pageController(v.chapter, v.page - 1) }
        if v.chapter > 0 { let prev = pages(v.chapter - 1); return pageController(v.chapter - 1, prev.count - 1) }
        return nil
    }
    func pageViewController(_ pvc: UIPageViewController, willTransitionTo pending: [UIViewController]) {
        userCurling = true
    }
    func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        userCurling = false
        guard completed, let v = pvc.viewControllers?.first as? PageViewController else { return }
        current = (v.chapter, v.page)
        pageChanged()
        savePosition()
        preloadNeighbors()
    }

    /// Заранее сверстать соседние страницы, чтобы загиб начинался без задержки и рывка
    private func preloadNeighbors() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !self.turning, let cur = self.pageVC.viewControllers?.first else { return }
            for vc in [self.pageViewController(self.pageVC, viewControllerAfter: cur),
                       self.pageViewController(self.pageVC, viewControllerBefore: cur)] {
                guard let vc else { continue }
                vc.loadViewIfNeeded()
                vc.view.frame = self.view.bounds
                vc.view.layoutIfNeeded()
            }
        }
    }

    // MARK: касания
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        timer.activity(pageTurn: false)
        if touch.phase == .began { lastTouchStart = Date() }
        if touch.view is UIControl { return false }               // нажатие на кнопку — не перелистывание
        if g is UIPanGestureRecognizer { panTouchStart = Date(); return true }
        let x = touch.location(in: view).x
        if g === sideTap {
            sideTouchStart = Date()
            return x <= view.bounds.width * 0.3 || x >= view.bounds.width * 0.7
        }
        centerTouchStart = Date()
        return x > view.bounds.width * 0.3 && x < view.bounds.width * 0.7
    }
    private var selectionStart = Date.distantPast
    private var lastTouchStart = Date.distantPast
    /// Настоящее выделение: больше одного знака (случайный тап иногда «выделяет» одну букву)
    private var hasSelection: Bool { (selectingTextView?.selectedRange.length ?? 0) > 1 }
    /// Выделение появилось уже во время этого касания — значит, его сделал сам тап, а не вы раньше
    private func selectionMadeBy(touchStart: Date) -> Bool { selectionStart >= touchStart.addingTimeInterval(-0.05) }
    private func clearSelection() { selectingTextView?.selectedRange = NSRange(location: 0, length: 0); selectingTextView = nil }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g is UIPanGestureRecognizer {
            // пока текст выделен или палец держали дольше 0,35 с (это выделение) — страницу не листать
            if hasSelection { return false }
            // пока идёт перелистывание по тапу, свайп не начинать: одновременно они роняют приложение
            if turning { return false }
            if Date().timeIntervalSince(panTouchStart) > 0.45 { return false }
            // свайп за последнюю (или перед первой) страницу: iOS в этом месте падает — не даём начать.
            // Вперёд с последней страницы — открываем «Вы прочитали книгу!»
            if let pan = g as? UIPanGestureRecognizer, let cur = pageVC.viewControllers?.first {
                let forward = pan.velocity(in: view).x < 0
                let next = forward ? pageViewController(pageVC, viewControllerAfter: cur)
                                   : pageViewController(pageVC, viewControllerBefore: cur)
                if next == nil {
                    if forward { DispatchQueue.main.async { self.showFinished() } }
                    return false
                }
            }
        }
        return true
    }
    func textViewDidChangeSelection(_ textView: UITextView) {
        if textView.selectedRange.length > 0 {
            if selectingTextView == nil {
                // новое выделение — только долгим нажатием; быстрые тапы (в т.ч. двойной) текст не выделяют
                if Date().timeIntervalSince(lastTouchStart) < 0.4 {
                    textView.selectedRange = NSRange(location: textView.selectedRange.location, length: 0)
                    return
                }
                selectionStart = Date()
                Diagnostics.log("выделение: \(textView.selectedRange.length) зн.")
            }
            selectingTextView = textView
        }
        else if selectingTextView === textView { selectingTextView = nil }
    }
    // тап-зоны: обычные — встроенные в перелистывание; поменянные — свои
    private func applyTapZones() {
        // встроенные тапы перелистывания выключены всегда: свои различают короткий тап и долгое нажатие
        for g in pageVC.gestureRecognizers where g is UITapGestureRecognizer { g.isEnabled = false }
        sideTap.isEnabled = true
    }
    @objc private func sideTapped(_ g: UITapGestureRecognizer) {
        // долгое нажатие (например, чтобы выделить текст) — не перелистывание
        guard Date().timeIntervalSince(sideTouchStart) < 0.5 else { return }
        if openImage(at: g) { return }
        if hasSelection && !selectionMadeBy(touchStart: sideTouchStart) {     // тап при выделении — снять его
            Diagnostics.log("тап: снято выделение, страница не листается")
            clearSelection(); return
        }
        clearSelection()
        let left = g.location(in: view).x < view.bounds.width / 2
        let forward = settings.swapTapZones ? left : !left
        // быстрые тапы подряд — страницы листаются мгновенно, без анимации
        let now = Date()
        let rapid = now.timeIntervalSince(lastSideTap) < 0.45
        lastSideTap = now
        // анимация «зависла» (iOS не сообщила о её конце) — сбросить, чтобы тапы снова работали
        if turning && now.timeIntervalSince(turnStarted) > 1.5 {
            Diagnostics.log("тап: перелистывание зависло — сброс")
            resetTurning()
        }
        if userCurling {                                           // палец уже тянет страницу — тап не нужен
            Diagnostics.log("тап: пропущен — страница перелистывается пальцем")
            return
        }
        if turning {                                               // тап во время анимации — запомнить и долистать после
            pendingTurns = max(-10, min(10, pendingTurns + (forward ? 1 : -1)))
            return
        }
        turn(forward: forward, fast: rapid)
    }
    /// Перелистнуть с анимацией; при быстрых тапах — та же анимация, только в 3 раза быстрее
    private func turn(forward: Bool, fast: Bool) {
        guard let cur = pageVC.viewControllers?.first,
              let vc = (forward ? pageViewController(pageVC, viewControllerAfter: cur)
                                : pageViewController(pageVC, viewControllerBefore: cur)) as? PageViewController
        else {
            pendingTurns = 0
            if forward { showFinished() }          // дальше страниц нет — книга дочитана
            return
        }
        turning = true
        turnStarted = Date()
        let started = turnStarted
        // страховка: если iOS не сообщит о конце анимации, через 1,5 с всё равно разблокировать тапы
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.turning, self.turnStarted == started else { return }
            Diagnostics.log("перелистывание: нет сигнала о конце анимации — сброс")
            self.resetTurning()
        }
        // быстрые тапы — быстрый загиб; спокойное листание — чуть медленнее обычного, мягко и плавно
        setCurlSpeed(fast ? 2.6 : 0.8)
        pageVC.setViewControllers([vc], direction: forward ? .forward : .reverse, animated: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.turning = false
                if self.pendingTurns != 0 {
                    let f = self.pendingTurns > 0
                    self.pendingTurns += f ? -1 : 1
                    self.turn(forward: f, fast: true)
                } else {
                    self.setCurlSpeed(1)
                    self.preloadNeighbors()
                }
            }
        }
        current = (vc.chapter, vc.page)
        pageChanged()
    }
    /// Все окна поверх книги (меню, заметки, настройки, итоги) — в светлом оформлении:
    /// тёмные надписи на светлом фоне читаются, а не теряются на просвечивающей странице
    override func present(_ vc: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        if !(vc is ImageViewerController) && !(vc is SelectionViewController) {
            vc.overrideUserInterfaceStyle = .light
        }
        super.present(vc, animated: animated, completion: completion)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        settingsOpen = false
        applyVolumeKeys()                               // окно заметок закрыли — кнопки громкости снова листают
    }

    // MARK: «Вы прочитали книгу!»
    private var finishedShownAt = Date.distantPast
    private func showFinished() {
        guard presentedViewController == nil, Date().timeIntervalSince(finishedShownAt) > 2 else { return }
        finishedShownAt = Date()
        book.progress = 1
        savePosition()                                 // книга отмечается прочитанной
        Diagnostics.log("книга дочитана — окно итогов")
        let host = UIHostingController(rootView: FinishedBookView(bookID: book.id, liveSeconds: timer.currentSeconds)
            .environmentObject(Store.shared))
        if let sheet = host.sheetPresentationController { sheet.detents = [.large()]; sheet.prefersGrabberVisible = true }
        present(host, animated: true)
    }

    // MARK: голосовые заметки
    private let micTab = UIButton(type: .custom)
    private func setupMicTab() {
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: "mic.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        cfg.contentInsets = .zero
        micTab.configuration = cfg
        micTab.backgroundColor = UIColor.black.withAlphaComponent(0.06)
        micTab.layer.cornerRadius = 12
        micTab.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]   // «язычок», свисающий сверху
        micTab.addTarget(self, action: #selector(openVoiceNote), for: .touchUpInside)
        view.addSubview(micTab)
        applyMicTab()
    }
    private func applyMicTab() {
        micTab.isHidden = true            // запись — из меню чтения (🎤), на странице ничего лишнего
        let dark = settings.theme.isDark
        micTab.tintColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.55)
        micTab.backgroundColor = (dark ? UIColor.white : UIColor.black).withAlphaComponent(0.12)
        // «хлястик» свисает с верхнего края экрана справа от Dynamic Island
        let w = view.bounds.width
        micTab.frame = CGRect(x: w * 0.76 - 22, y: 0, width: 44, height: 34)
        var cfg = micTab.configuration
        cfg?.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0)
        micTab.configuration = cfg
        view.bringSubviewToFront(micTab)
    }
    private var currentPageLabel: String {
        let p = pages(current.chapter)
        let n = numberText(current.chapter, current.page, p.count)
        return n.isEmpty ? "глава \(current.chapter + 1), стр. \(current.page + 1)" : "стр. " + n
    }
    @objc private func openVoiceNote() {
        guard presentedViewController == nil else { return }
        setChrome(hidden: true)
        volumePager.stop()                              // микрофону нужна своя аудиосессия
        let chapter = current.chapter, offset = currentOffset(), label = currentPageLabel
        let id = book.id, title = book.title
        let host = UIHostingController(rootView: VoiceNoteSheet { [weak self] text, secs in
            Store.shared.addVoiceNote(VoiceNote(bookID: id, bookTitle: title, chapter: chapter, offset: offset,
                                                pageLabel: label, text: text, seconds: secs))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self?.toast("Заметка сохранена")
        }.onDisappear { [weak self] in self?.applyVolumeKeys() })
        if let sheet = host.sheetPresentationController {
            let small = UISheetPresentationController.Detent.Identifier("voice")
            sheet.detents = [.custom(identifier: small) { _ in 300 }, .medium()]
            sheet.largestUndimmedDetentIdentifier = small
            sheet.prefersGrabberVisible = true
        }
        present(host, animated: true)
    }
    private func showVoiceNotesList() {
        volumePager.stop()                              // микрофону нужна своя аудиосессия
        let host = UIHostingController(rootView: NavigationStack {
            VoiceNotesListView(bookID: book.id, onOpen: { [weak self] n in
                guard let self else { return }
                self.dismiss(animated: true)
                let p = self.pages(n.chapter)
                self.show(n.chapter, p.page(containing: n.offset), animated: false, forward: true)
                self.savePosition()
                self.applyVolumeKeys()
            }, recordPlace: (current.chapter, currentOffset(), currentPageLabel))
        }.environmentObject(Store.shared))
        if let sheet = host.sheetPresentationController { sheet.detents = [.medium(), .large()]; sheet.prefersGrabberVisible = true }
        host.presentationController?.delegate = self
        present(host, animated: true)
    }
    private func toast(_ text: String) {
        let l = PaddedLabel()
        l.text = text
        l.font = .systemFont(ofSize: 15, weight: .semibold)
        l.textColor = .white
        l.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        l.layer.cornerRadius = 16
        l.clipsToBounds = true
        l.sizeToFit()
        l.center = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.18)
        l.alpha = 0
        view.addSubview(l)
        UIView.animate(withDuration: 0.25) { l.alpha = 1 } completion: { _ in
            UIView.animate(withDuration: 0.4, delay: 1.4) { l.alpha = 0 } completion: { _ in l.removeFromSuperview() }
        }
    }

    // MARK: картинки — по нажатию открываются на весь экран с увеличением
    private func openImage(at g: UIGestureRecognizer) -> Bool {
        guard !hasSelection, let page = pageVC.viewControllers?.first as? PageViewController,
              let img = page.image(at: g.location(in: page.view)) else { return false }
        setChrome(hidden: true)
        let vc = ImageViewerController(image: img)
        vc.modalPresentationStyle = .overFullScreen
        vc.modalTransitionStyle = .crossDissolve
        present(vc, animated: true)
        return true
    }

    // MARK: листание кнопками громкости
    private lazy var volumePager = VolumeButtonPager(host: view) { [weak self] up in
        self?.volumeTurn(forward: !up)          // вниз — вперёд, вверх — назад
    }
    private func applyVolumeKeys() {
        if settings.volumeKeys, view.window != nil { volumePager.start() } else { volumePager.stop() }
    }
    private var settingsOpen = false
    private func volumeTurn(forward: Bool) {
        // поверх книги открыто окно (меню, заметки, запись) — громкость не листает:
        // при включении микрофона iOS сама «двигает» громкость, и страница перелистывалась
        if presentedViewController != nil && !settingsOpen {
            Diagnostics.log("громкость: пропущено — открыто окно")
            return
        }
        guard !userCurling else { return }
        timer.activity(pageTurn: false)
        clearSelection()
        let now = Date()
        let rapid = now.timeIntervalSince(lastSideTap) < 0.45
        lastSideTap = now
        if turning && now.timeIntervalSince(turnStarted) > 1.5 { resetTurning() }
        if turning { pendingTurns = max(-10, min(10, pendingTurns + (forward ? 1 : -1))); return }
        turn(forward: forward, fast: rapid)
    }

    private func resetTurning() {
        turning = false
        pendingTurns = 0
        setCurlSpeed(1)
    }
    /// Скорость анимации загиба страницы (меняется скорость времени у слоя перелистывания)
    private func setCurlSpeed(_ speed: Float) {
        let layer = pageVC.view.layer
        guard layer.speed != speed else { return }
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.timeOffset = now
        layer.beginTime = CACurrentMediaTime()
        layer.speed = speed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g === sideTap || g === centerTapRecognizer              // свои тапы не мешают выделению; свайп — как обычно
    }
    @objc private func centerTap(_ g: UITapGestureRecognizer) {
        guard Date().timeIntervalSince(centerTouchStart) < 0.5 else { return }   // долгое нажатие — это выделение
        if openImage(at: g) { return }
        if hasSelection && !selectionMadeBy(touchStart: centerTouchStart) { clearSelection(); return }
        clearSelection()
        setChrome(hidden: !chromeHidden)
    }
    private var chromeHideWork: DispatchWorkItem?
    /// Цвет кнопок и ползунка яркости под фон: на тёмных — светлые, на светлых — чёрные
    private func applyChromeColors() {
        let dark = settings.theme.isDark
        let c = dark ? UIColor(white: 0.85, alpha: 1) : UIColor.black
        for b in chromeButtons { b.configuration?.baseForegroundColor = c }
        brightness.dark = dark
    }
    @objc private func brightnessChanged() {
        (view.window?.windowScene?.screen ?? UIScreen.main).brightness = brightness.value
    }
    /// Показать или спрятать кнопки; показанные — сами исчезают через 2 секунды
    private func setChrome(hidden: Bool) {
        chromeHideWork?.cancel()
        chromeHidden = hidden
        if !hidden { brightness.value = (view.window?.windowScene?.screen ?? UIScreen.main).brightness }
        for b in chromeViews { b.isUserInteractionEnabled = !hidden }
        UIView.animate(withDuration: hidden ? 0.35 : 0.25) {
            for b in self.chromeViews {
                b.alpha = hidden ? 0 : 1
                b.transform = hidden ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
            }
        }
        if !hidden {
            let work = DispatchWorkItem { [weak self] in self?.setChrome(hidden: true) }
            chromeHideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
        }
    }
    /// Оглавление — слева сверху, «Аа» — справа сверху — на уровне Dynamic Island (там, где были время и батарея)
    private func layoutChromeButtons() {
        let safe = view.window?.safeAreaInsets ?? view.safeAreaInsets
        let size: CGFloat = 40, gap: CGFloat = 10
        let centerY = safe.top >= 40 ? safe.top * 0.5 + 1 : 12 + size / 2     // с «островком» — по его центру, иначе — у верхнего края
        let left = max(safe.left, 0) + 18, right = view.bounds.width - max(safe.right, 0) - 18
        let saved = chromeButtons.map { $0.transform }
        for b in chromeButtons { b.transform = .identity }
        _ = gap
        let w = view.bounds.width
        if safe.top >= 40 && w < view.bounds.height {
            // посередине между краем Dynamic Island (~126 pt шириной) и краем экрана
            let mid = (w - 126) / 4
            tocButton.frame = CGRect(x: mid - size / 2, y: centerY - size / 2, width: size, height: size)
            settingsButton.frame = CGRect(x: w - mid - size / 2, y: centerY - size / 2, width: size, height: size)
        } else {
            tocButton.frame = CGRect(x: left, y: centerY - size / 2, width: size, height: size)
            settingsButton.frame = CGRect(x: right - size, y: centerY - size / 2, width: size, height: size)
        }
        // «Назад» — внизу слева, в закруглении экрана
        let bottomY = view.bounds.height - size - max(safe.bottom, 12) * 0.25 - 4
        backButton.frame = CGRect(x: left + 12, y: bottomY, width: size, height: size)
        // меню (оглавление, закладки, прогресс, «Аа») — внизу справа, зеркально «Назад»
        tocButton.frame = CGRect(x: right - 12 - size, y: bottomY, width: size, height: size)
        for (b, t) in zip(chromeButtons, saved) { b.transform = t }
        // яркость: ровно посередине между краем текста и краем экрана, в правом верхнем поле
        let bt = brightness.transform
        brightness.transform = .identity
        let ins = insets
        brightness.frame = CGRect(x: view.bounds.width - ins.right / 2 - 13, y: ins.top + 20, width: 26, height: 270)
        brightness.transform = bt
        for b in chromeViews { view.bringSubviewToFront(b) }
        applyMicTab()
    }

    // MARK: меню выделения — «В цитаты» и «Поделиться»
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        let s = textView.textStorage.string as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= s.length else { return nil }
        let text = s.substring(with: range)
        timer.activity(pageTurn: false)
        let quote = UIAction(title: "В цитаты", image: UIImage(systemName: "quote.opening")) { [weak self] _ in
            guard let self else { return }
            Store.shared.addQuote(text, book: self.book)
            textView.selectedRange = NSRange(location: 0, length: 0)
        }
        let share = UIAction(title: "Поделиться", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            guard let self else { return }
            let q = Quote(bookID: self.book.id, bookTitle: self.book.title, bookAuthor: self.book.author, text: text)
            self.share([q.signed], from: textView)
        }
        let more = UIAction(title: "Выделить больше", image: UIImage(systemName: "text.append")) { [weak self] _ in
            guard let self, let p = self.chapters[self.current.chapter] else { return }
            textView.selectedRange = NSRange(location: 0, length: 0)
            let chapterRange = NSRange(location: range.location + textView.tag, length: range.length)
            let vc = SelectionViewController(text: p.text.string, range: chapterRange, settings: self.settings, insets: self.insets) { [weak self] t in
                guard let self else { return }
                Store.shared.addQuote(t, book: self.book)
            } onShare: { [weak self] t, src in
                guard let self else { return }
                let q = Quote(bookID: self.book.id, bookTitle: self.book.title, bookAuthor: self.book.author, text: t)
                let avc = UIActivityViewController(activityItems: [q.signed], applicationActivities: nil)
                avc.popoverPresentationController?.sourceView = src
                src.window?.rootViewController?.topMost.present(avc, animated: true)
            }
            vc.modalPresentationStyle = .fullScreen
            self.present(vc, animated: true)
        }
        return UIMenu(children: [quote, share, more])
    }
    private func share(_ items: [Any], from source: UIView) {
        let avc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        avc.popoverPresentationController?.sourceView = source
        present(avc, animated: true)
    }

    // MARK: шкала книги — перемотка в любое место
    private func target(for v: Float) -> (chapter: Int, page: Int) {
        if let total = totalPages(), total > 0 {
            var g = min(total - 1, max(0, Int(Double(v) * Double(total))))
            for (c, n) in pageCounts.enumerated() {
                let k = n ?? 0
                if g < k { return (c, min(g, pages(c).count - 1)) }
                g -= k
            }
        }
        let n = max(1, content.chapterCount)
        let x = Double(min(max(v, 0), 1)) * Double(n)
        let c = min(n - 1, Int(x))
        let p = pages(c)
        let page = min(p.count - 1, max(0, Int((x - Double(c)) * Double(p.count))))
        return (c, page)
    }
    @objc private func sliderMoved() {
        progressLabel.text = "\(Int((slider.value * 100).rounded())) %"
        progressLabel.sizeToFit()
        timer.activity(pageTurn: false)
    }
    @objc private func sliderReleased() {
        let t = target(for: slider.value)
        show(t.chapter, t.page, animated: false, forward: true)
        savePosition()
    }

    // MARK: кнопки
    @objc private func close() { dismiss(animated: true) }
    @objc private func smaller() { changeFont(-1) }
    @objc private func larger() { changeFont(1) }
    private func changeFont(_ d: CGFloat) {
        let off = currentOffset()
        settings.fontSize = min(34, max(14, settings.fontSize + d))
        settings.save()
        relayout(goTo: current.chapter, offset: off)
    }
    private func themeMenu() -> UIMenu {
        UIMenu(children: PaperTheme.allCases.map { t in
            UIAction(title: t.name, state: t == settings.theme ? .on : .off) { [weak self] _ in
                guard let self else { return }
                let off = self.currentOffset()
                self.settings.theme = t
                self.settings.save()
                self.relayout(goTo: self.current.chapter, offset: off)
                self.setNeedsStatusBarAppearanceUpdate()
            }
        })
    }
    @objc private func showSettings() {
        settingsOpen = true
        let off = currentOffset()
        let host = UIHostingController(rootView: ReaderSettingsView(settings: settings) { [weak self] new in
            guard let self else { return }
            let needsLayout = new.fontSize != self.settings.fontSize || new.lineSpacing != self.settings.lineSpacing
                || new.fontFamily != self.settings.fontFamily
                || new.theme != self.settings.theme || new.topInset != self.settings.topInset
                || new.bottomInset != self.settings.bottomInset
                || new.fontWeight != self.settings.fontWeight || new.hyphenate != self.settings.hyphenate
            self.settings = new
            new.save()
            if needsLayout { self.relayout(goTo: self.current.chapter, offset: off) }
            self.applyOrientation()
            self.applyTapZones()
            self.applyVolumeKeys()
            self.applyMicTab()
        })
        if let sheet = host.sheetPresentationController {
            // невысокая панель, страница сверху не затемняется — изменения видны сразу
            let small = UISheetPresentationController.Detent.Identifier("small")
            sheet.detents = [.custom(identifier: small) { ctx in ctx.maximumDetentValue * 0.46 }, .large()]
            sheet.selectedDetentIdentifier = small
            sheet.largestUndimmedDetentIdentifier = small
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        host.presentationController?.delegate = self
        present(host, animated: true)
    }
    @objc private func showToc() {
        var notesAction: (() -> Void)? = nil
        if settings.voiceNotes {
            notesAction = { [weak self] in self?.dismiss(animated: true) { self?.showVoiceNotesList() } }
        }
        setChrome(hidden: true)
        let entries = content.toc.isEmpty
            ? (0..<content.chapterCount).map { TocEntry(title: "Глава \($0 + 1)", chapter: $0, anchor: nil, block: nil, level: 1) }
            : content.toc
        let host = UIHostingController(rootView: TocView(entries: entries, currentChapter: current.chapter, bookID: book.id,
            onSelect: { [weak self] e in
                self?.dismiss(animated: true)
                self?.go(to: e)
            },
            onBookmark: { [weak self] bm in
                guard let self else { return }
                self.dismiss(animated: true)
                let p = self.pages(bm.chapter)
                self.show(bm.chapter, p.page(containing: bm.offset), animated: true, forward: bm.chapter >= self.current.chapter)
                self.savePosition()
            },
            currentPlace: (current.chapter, currentRange),
            onToggleBookmark: { [weak self] in self?.toggleBookmark() },
            onVoiceNotes: notesAction,
            onSettings: { [weak self] in
                self?.dismiss(animated: true) { self?.showSettings() }
            },
            progress: book.progress,
            liveSeconds: timer.currentSeconds,
            totalPages: totalPages(),
            chapterLeftChars: {
                guard let p = self.chapters[self.current.chapter], self.current.page < p.ranges.count else { return nil }
                return max(0, p.text.string.length - NSMaxRange(p.ranges[self.current.page]))
            }(),
            placeLabel: { [weak self] v in
                guard let self else { return "" }
                let c = min(max(0, self.content.chapterCount - 1), Int(v * Double(max(1, self.content.chapterCount))))
                return entries.last(where: { $0.chapter <= c })?.title ?? "Глава \(c + 1)"
            },
            onSeek: { [weak self] v in
                guard let self else { return }
                self.timer.activity(pageTurn: false)
                let t = self.target(for: Float(v))
                self.show(t.chapter, t.page, animated: false, forward: true)
                self.savePosition()
            }).environmentObject(Store.shared))
        if let sheet = host.sheetPresentationController { sheet.detents = [.medium(), .large()]; sheet.prefersGrabberVisible = true }
        present(host, animated: true)
    }
    private func go(to e: TocEntry) {
        let p = pages(e.chapter)
        var offset = 0
        if let a = e.anchor, let o = p.text.anchors[a] { offset = o }
        else if let b = e.block, b < p.text.blockStarts.count { offset = p.text.blockStarts[b] }
        show(e.chapter, p.page(containing: offset), animated: true, forward: e.chapter >= current.chapter)
        savePosition()
    }
}

// MARK: - Таймер чтения: время идёт, только пока открыт текст и есть активность (20 с)

final class ReadingTimer {
    private let bookID: UUID
    private var startProgress: Double
    private var seconds = 0
    private var pages = 0
    private var sessionStart = Date()
    private var lastActivity = Date()
    private var lastTick = Date()
    private var tick: Timer?
    private let motion = CMMotionManager()
    static let idleLimit: TimeInterval = 20

    init(bookID: UUID, startProgress: Double) { self.bookID = bookID; self.startProgress = startProgress }

    func start() {
        sessionStart = Date(); lastActivity = Date(); lastTick = Date(); seconds = 0; pages = 0; pageShownAt = Date()
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 0.25
            motion.startDeviceMotionUpdates()
        }
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.beat() }
    }
    func resume() { if tick == nil { start() } }
    var currentSeconds: Int { seconds }
    /// Страница считается прочитанной, только если на ней провели хотя бы столько секунд.
    /// Быстрое пролистывание — это не чтение: такие страницы в «дни с книгой» не идут.
    static let minSecondsPerPage: TimeInterval = 6
    private var pageShownAt = Date()
    func activity(pageTurn: Bool) {
        let now = Date()
        lastActivity = now
        if pageTurn {
            if now.timeIntervalSince(pageShownAt) >= ReadingTimer.minSecondsPerPage { pages += 1 }
            pageShownAt = now
        }
    }
    private func beat() {
        let now = Date()
        if let m = motion.deviceMotion {
            let r = m.rotationRate, a = m.userAcceleration
            if r.x * r.x + r.y * r.y + r.z * r.z > 0.03 * 0.03 || a.x * a.x + a.y * a.y + a.z * a.z > 0.02 * 0.02 { lastActivity = now }
        }
        let d = now.timeIntervalSince(lastTick)
        lastTick = now
        if d > 0, d <= 5, now.timeIntervalSince(lastActivity) <= ReadingTimer.idleLimit { seconds += Int(d.rounded()) }
    }
    func pause(progress: Double) { flush(progress: progress); tick?.invalidate(); tick = nil; motion.stopDeviceMotionUpdates() }
    func stop(progress: Double) { pause(progress: progress) }
    private func flush(progress: Double) {
        if seconds >= 5 {
            Store.shared.addSession(ReadingSession(bookID: bookID, start: sessionStart, seconds: seconds, pages: pages,
                                                   progressFrom: startProgress, progressTo: progress))
        }
        startProgress = progress
        seconds = 0; pages = 0; sessionStart = Date()
    }
}

// MARK: - Поворот экрана: библиотека всегда вертикально, книга — по настройке

enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait
    static func set(_ m: UIInterfaceOrientationMask, from window: UIWindow?) {
        mask = m
        guard let window, let scene = window.windowScene else { return }
        var vc = window.rootViewController
        while let v = vc {
            v.setNeedsUpdateOfSupportedInterfaceOrientations()
            vc = v.presentedViewController
        }
        if m == .portrait || m == .landscapeLeft || m == .landscapeRight {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: m)) { _ in }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Diagnostics.installCrashHandlers()
        return true
    }
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

// MARK: - SwiftUI-обёртка

struct ReaderScreen: UIViewControllerRepresentable {
    let book: Book
    func makeUIViewController(context: Context) -> UINavigationController {
        let url = Store.shared.fileURL(book)
        let root: UIViewController
        if let content = BookParser.open(url: url, format: book.format) {
            root = ReaderViewController(book: book, content: content)
        } else {
            root = UIHostingController(rootView: Text("Не удалось открыть книгу").foregroundStyle(.secondary))
        }
        let nav = UINavigationController(rootViewController: root)
        nav.modalPresentationStyle = .fullScreen
        return nav
    }
    func updateUIViewController(_ vc: UINavigationController, context: Context) {}
}


extension UIViewController {
    var topMost: UIViewController { presentedViewController?.topMost ?? self }
}

// MARK: - «Выделить больше»: глава сплошной лентой — выделение тянется вниз, текст прокручивается сам

final class SelectionViewController: UIViewController, UITextViewDelegate {
    private let text: NSAttributedString
    private let initial: NSRange
    private let settings: ReaderSettings
    private let pageInsets: UIEdgeInsets
    private let onQuote: (String) -> Void
    private let onShare: (String, UIView) -> Void
    private let textView = UITextView()
    private let hint = UILabel()
    private var positioned = false
    private var doneButton = UIButton(), quoteButton = UIButton(), shareButton = UIButton()

    init(text: NSAttributedString, range: NSRange, settings: ReaderSettings, insets: UIEdgeInsets,
         onQuote: @escaping (String) -> Void, onShare: @escaping (String, UIView) -> Void) {
        self.text = text
        self.initial = range
        self.settings = settings
        self.pageInsets = insets
        self.onQuote = onQuote
        self.onShare = onShare
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = settings.theme.background
        if let img = settings.theme.image {
            let bg = UIImageView(image: img)
            bg.contentMode = .scaleToFill
            bg.frame = view.bounds
            bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(bg)
        }
        // текст без служебных отметок вёрстки страниц
        let m = NSMutableAttributedString(attributedString: text)
        m.removeAttribute(.ikJustify, range: NSRange(location: 0, length: m.length))
        textView.attributedText = m
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.tintColor = UIColor(red: 0.30, green: 0.66, blue: 0.36, alpha: 1)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        textView.contentInsetAdjustmentBehavior = .never
        view.addSubview(textView)

        let tint = UIColor(red: 0.30, green: 0.66, blue: 0.36, alpha: 1)
        func make(_ title: String?, _ symbol: String, _ action: Selector) -> UIButton {
            var cfg = UIButton.Configuration.glass()
            cfg.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
            if let title { cfg.title = title; cfg.imagePadding = 6 }
            cfg.baseForegroundColor = tint
            cfg.cornerStyle = .capsule
            let b = UIButton(configuration: cfg)
            b.addTarget(self, action: action, for: .touchUpInside)
            view.addSubview(b)
            return b
        }
        doneButton = make(nil, "xmark", #selector(close))
        quoteButton = make("В цитаты", "quote.opening", #selector(saveQuote))
        shareButton = make(nil, "square.and.arrow.up", #selector(shareQuote))

        hint.text = "Тяните ползунок выделения вниз — текст прокрутится сам"
        hint.font = .systemFont(ofSize: 13, weight: .medium)
        hint.textColor = settings.theme.text.withAlphaComponent(0.6)
        hint.textAlignment = .center
        hint.numberOfLines = 2
        view.addSubview(hint)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        let w = view.bounds.width, h = view.bounds.height
        let top = max(safe.top, 20) + 44, bottom = max(safe.bottom, 12) + 58
        textView.frame = CGRect(x: 0, y: 0, width: w, height: h)
        textView.textContainerInset = UIEdgeInsets(top: top, left: pageInsets.left, bottom: bottom, right: pageInsets.right)
        let y = max(safe.top, 20) - 4
        doneButton.frame = CGRect(x: 18, y: y, width: 40, height: 40)
        hint.frame = CGRect(x: 70, y: y, width: w - 140, height: 40)
        let by = h - max(safe.bottom, 12) - 46
        shareButton.frame = CGRect(x: 18 + 12, y: by, width: 44, height: 44)
        quoteButton.frame = CGRect(x: w - 18 - 150, y: by, width: 150, height: 44)
        if !positioned, textView.bounds.width > 0 {
            positioned = true
            textView.layoutIfNeeded()
            if let start = textView.position(from: textView.beginningOfDocument, offset: initial.location) {
                let caret = textView.caretRect(for: start)
                let maxY = max(0, textView.contentSize.height - textView.bounds.height)
                textView.setContentOffset(CGPoint(x: 0, y: min(maxY, max(0, caret.minY - top - 40))), animated: false)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
        textView.selectedRange = initial
    }

    private var selectedText: String {
        let r = textView.selectedRange
        let s = textView.attributedText.string as NSString
        guard r.location != NSNotFound, r.length > 0, NSMaxRange(r) <= s.length else { return "" }
        return s.substring(with: r)
    }
    @objc private func close() { dismiss(animated: true) }
    @objc private func saveQuote() {
        let t = selectedText
        guard !t.isEmpty else { return }
        onQuote(t)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss(animated: true)
    }
    @objc private func shareQuote() {
        let t = selectedText
        guard !t.isEmpty else { return }
        onShare(t, shareButton)
    }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        UIMenu(children: [
            UIAction(title: "В цитаты", image: UIImage(systemName: "quote.opening")) { [weak self] _ in self?.saveQuote() },
            UIAction(title: "Поделиться", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.shareQuote() }
        ])
    }
}


// MARK: - Ползунок яркости: тонкая вертикальная линия в правом поле страницы

final class BrightnessSlider: UIControl {
    private let track = UIView()
    private let fill = UIView()
    private let thumb = UIVisualEffectView(effect: UIGlassEffect(style: .clear))   // прозрачное стекло
    var onDragging: (Bool) -> Void = { _ in }

    var dark = false {
        didSet {
            let c: UIColor = dark ? .white : .black
            track.backgroundColor = c.withAlphaComponent(dark ? 0.22 : 0.18)
            fill.backgroundColor = c.withAlphaComponent(dark ? 0.55 : 0.45)
            thumb.layer.borderColor = c.withAlphaComponent(dark ? 0.3 : 0.15).cgColor
        }
    }
    /// 0…1, верх — светлее
    var value: CGFloat = 0.5 { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.backgroundColor = UIColor.black.withAlphaComponent(0.18)
        track.layer.cornerRadius = 1.5
        fill.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        fill.layer.cornerRadius = 1.5
        thumb.layer.cornerRadius = 11
        thumb.clipsToBounds = true
        thumb.layer.borderWidth = 0.5
        thumb.layer.borderColor = UIColor.black.withAlphaComponent(0.15).cgColor
        track.isHidden = true      // полоски не видно — по невидимой дорожке ездит только стеклянная кнопка
        fill.isHidden = true
        [track, fill, thumb].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    private var trackRect: CGRect {
        CGRect(x: bounds.midX - 1.5, y: 12, width: 3, height: max(20, bounds.height - 24))
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let r = trackRect
        track.frame = r
        let y = r.maxY - value * r.height
        fill.frame = CGRect(x: r.minX, y: y, width: r.width, height: r.maxY - y)
        thumb.frame = CGRect(x: bounds.midX - 11, y: y - 11, width: 22, height: 22)
    }
    private func set(from p: CGPoint) {
        let r = trackRect
        value = min(1, max(0, (r.maxY - p.y) / r.height))
        sendActions(for: .valueChanged)
    }
    @objc private func pan(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: onDragging(true); set(from: g.location(in: self))
        case .changed: set(from: g.location(in: self))
        default: onDragging(false)
        }
    }
    @objc private func tap(_ g: UITapGestureRecognizer) {
        onDragging(true); set(from: g.location(in: self)); onDragging(false)
    }
}


// MARK: - Кнопки громкости как перелистывание
// Нажатие меняет системную громкость — ловим это и сразу возвращаем громкость назад.
// Системный индикатор громкости прячется скрытым MPVolumeView.

final class VolumeButtonPager: NSObject {
    private weak var host: UIView?
    private let onPress: (_ up: Bool) -> Void
    private var volumeView: MPVolumeView?
    private var observation: NSKeyValueObservation?
    private var base: Float = 0.5
    private var original: Float?
    private var resetting = false
    private(set) var running = false

    init(host: UIView, onPress: @escaping (_ up: Bool) -> Void) {
        self.host = host
        self.onPress = onPress
    }

    private var slider: UISlider? { volumeView?.subviews.compactMap { $0 as? UISlider }.first }

    func start() {
        guard !running, let host else { return }
        let session = AVAudioSession.sharedInstance()
        // .playback (вместе с другим звуком): тогда кнопки управляют громкостью медиа, а не звонка,
        // и изменение громкости до нас доходит. С .ambient при тишине кнопки меняли звонок — и ничего не происходило
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            Diagnostics.log("громкость: не удалось включить аудиосессию: \(error.localizedDescription)")
        }
        // скрытый регулятор громкости: пока он на экране, системный значок громкости не всплывает.
        // Он должен быть внутри окна (за его пределами iOS его не учитывает) — крошечный и почти прозрачный
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.alpha = 0.01
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false
        (host.window ?? host).addSubview(v)
        volumeView = v
        let current = session.outputVolume
        original = current
        // на краях (0 или 100%) одно из направлений не поймать — чуть отодвигаем от края
        base = min(0.9375, max(0.0625, current))
        if abs(base - current) > 0.001 { setVolume(base) }
        observation = session.observe(\.outputVolume, options: [.new, .old]) { [weak self] _, change in
            guard let self, let new = change.newValue else { return }
            DispatchQueue.main.async { self.volumeChanged(new) }
        }
        running = true
        Diagnostics.log(String(format: "громкость: листание включено (громкость %.2f)", current))
    }

    func stop() {
        guard running else { return }
        observation?.invalidate()
        observation = nil
        if let o = original, abs(o - base) > 0.001 { setVolume(o) }   // вернуть громкость как была
        let v = volumeView
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { v?.removeFromSuperview() }
        volumeView = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        running = false
    }

    private func volumeChanged(_ new: Float) {
        guard running else { return }
        if resetting || abs(new - base) < 0.001 { return }
        Diagnostics.log(new > base ? "громкость: кнопка вверх" : "громкость: кнопка вниз")
        onPress(new > base)
        setVolume(base)
    }

    private func setVolume(_ value: Float) {
        resetting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.slider?.value = value
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.resetting = false }
        }
    }
}


// MARK: - Просмотр картинки: щипок и двойной тап — увеличить, тап или свайп вниз — закрыть

final class ImageViewerController: UIViewController, UIScrollViewDelegate {
    private let image: UIImage
    private let scroll = UIScrollView()
    private let imageView = UIImageView()
    private let closeButton = UIButton(configuration: .clearGlass())

    init(image: UIImage) { self.image = image; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        // фон — размытая и затемнённая страница книги, а не сплошная чернота
        view.backgroundColor = .clear
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)
        let dim = UIView(frame: view.bounds)
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dim)
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 6
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.layer.shadowColor = UIColor.black.cgColor
        imageView.layer.shadowOpacity = 0.4
        imageView.layer.shadowRadius = 18
        scroll.addSubview(imageView)

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: self, action: #selector(close))
        single.require(toFail: double)
        scroll.addGestureRecognizer(single)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(close))
        swipe.direction = .down
        scroll.addGestureRecognizer(swipe)

        var cfg = UIButton.Configuration.clearGlass()
        cfg.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        cfg.baseForegroundColor = .white
        cfg.cornerStyle = .capsule
        closeButton.configuration = cfg
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        view.addSubview(closeButton)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        if scroll.zoomScale == 1 {
            imageView.frame = scroll.bounds.insetBy(dx: 16, dy: 60)   // поля — видно размытую книгу вокруг
            scroll.contentSize = scroll.bounds.size
        }
        let safe = view.safeAreaInsets
        closeButton.frame = CGRect(x: view.bounds.width - 18 - 44, y: max(safe.top, 20), width: 44, height: 44)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if scroll.zoomScale > 1.01 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let p = g.location(in: imageView)
            let w = scroll.bounds.width / 3, h = scroll.bounds.height / 3
            scroll.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
        }
    }
    @objc private func close() { dismiss(animated: true) }
}


/// Подпись с отступами — для всплывающего «Заметка сохранена»
final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: 16, dy: 8)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 32, height: s.height + 16)
    }
    override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }
}
