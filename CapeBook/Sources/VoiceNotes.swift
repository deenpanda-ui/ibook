import SwiftUI
import AVFoundation
import Speech

// MARK: - Голосовая заметка: надиктованная мысль, привязанная к книге и странице

struct VoiceNote: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var bookID: UUID
    var bookTitle: String
    var chapter: Int
    var offset: Int
    var pageLabel: String          // «стр. 57 из 312» — как было на экране
    var text: String
    var seconds: Int
    var createdAt: Date = Date()
}

// MARK: - Запись с распознаванием речи на лету (русский язык, на устройстве, если iOS это умеет)

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var level: Float = 0            // 0…1 — индикатор голоса
    @Published var elapsed: TimeInterval = 0
    @Published var text = ""                   // распознанный текст, растёт по ходу речи
    @Published var error: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private var startedAt = Date()
    private var tick: Timer?
    private var committed = ""                 // текст прошлых отрезков (распознавание иногда начинает заново)
    private var lastPartial = ""               // последний промежуточный текст текущего отрезка
    private let box = RequestBox()             // куда микрофон отдаёт звук (меняется при перезапуске распознавания)
    @Published var engineName = ""             // какой движок сейчас пишет
    @Published var preparing: String?          // «Загружаю модель речи…»
    // новый движок iOS 26 (SpeechAnalyzer): лучше делит речь на предложения и ставит знаки
    private var analyzer: SpeechAnalyzer?
    private var feeder: AnalyzerFeeder?
    private var resultsTask: Task<Void, Never>?
    private var finalized = ""
    private var volatile = ""
    // скачанная модель GigaAM (Сбер)
    private var giga: GigaAMEngine?
    private var gigaText = ""
    private var gigaSpeaking = false

    /// Русский в новом движке iOS 26 (nil — языка нет, работает прежнее распознавание)
    static func modernLocale() async -> Locale? {
        await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ru-RU"))
    }
    static func modernInstalled(_ l: Locale) async -> Bool {
        let installed = await SpeechTranscriber.installedLocales
        return installed.contains { $0.identifier(.bcp47) == l.identifier(.bcp47) }
    }
    /// Скачать модель речи (её хранит сама iOS, к размеру приложения она не добавляется)
    static func downloadModern(_ l: Locale) async throws {
        let t = SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        if let req = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
            try await req.downloadAndInstall()
        }
    }

    /// Запустить новый движок; false — не получилось, тогда пишем прежним
    private func startModern(_ loc: Locale, inputFormat: AVAudioFormat) async -> Bool {
        let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        do {
            if !(await Self.modernInstalled(loc)) {
                preparing = "Загружаю модель речи iOS… (один раз)"
                try await Self.downloadModern(loc)
                preparing = nil
            }
        } catch {
            preparing = nil
            Diagnostics.log("заметка: модель iOS 26 не загрузилась: \(error.localizedDescription)")
            return false
        }
        guard let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]),
              let conv = AVAudioConverter(from: inputFormat, to: fmt) else { return false }
        let an = SpeechAnalyzer(modules: [t])
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        do { try await an.start(inputSequence: stream) } catch {
            Diagnostics.log("заметка: новый движок не запустился: \(error.localizedDescription)")
            return false
        }
        analyzer = an
        feeder = AnalyzerFeeder(converter: conv, format: fmt, continuation: cont)
        finalized = ""; volatile = ""
        resultsTask = Task { [weak self] in
            do {
                for try await r in t.results {
                    guard let self else { return }
                    let piece = String(r.text.characters)
                    if r.isFinal {
                        self.finalized = Self.join(self.finalized, piece.trimmingCharacters(in: .whitespaces))
                        self.volatile = ""
                    } else {
                        self.volatile = piece.trimmingCharacters(in: .whitespaces)
                    }
                    self.text = Self.join(self.finalized, self.volatile)
                }
            } catch {
                Diagnostics.log("заметка: ошибка распознавания: \(error.localizedDescription)")
            }
        }
        return true
    }

    static var useServer: Bool {
        get { UserDefaults.standard.bool(forKey: "vn.server") }
        set { UserDefaults.standard.set(newValue, forKey: "vn.server") }
    }
    static var onDevice: Bool { SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))?.supportsOnDeviceRecognition ?? false }

    /// Спросить доступ к микрофону и распознаванию речи
    static func requestPermissions(speech needSpeech: Bool = true) async -> String? {
        if needSpeech {
            let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
            guard speech == .authorized else { return "Нет доступа к распознаванию речи. Разрешите в Настройках → CapeBook." }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { return "Нет доступа к микрофону. Разрешите в Настройках → CapeBook." }
        return nil
    }

    func start() async {
        guard !isRecording else { return }
        error = nil
        var useGiga = GigaAMStore.shared.active
        if let e = await Self.requestPermissions(speech: !useGiga) { error = e; return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { self.error = "Не удалось включить микрофон."; return }

        text = ""; committed = ""; lastPartial = ""; elapsed = 0; level = 0

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // скачанная GigaAM — в первую очередь; не загрузилась — стандартные средства iOS
        if useGiga {
            preparing = "Загружаю GigaAM…"
            let eng = await Task.detached(priority: .userInitiated) { GigaAMEngine.load() }.value
            preparing = nil
            if let eng {
                giga = eng
                gigaText = ""; gigaSpeaking = false
                eng.begin(inputFormat: format, onText: { [weak self] t in
                    Task { @MainActor in
                        guard let self else { return }
                        self.gigaText = t
                        self.text = t + (self.gigaSpeaking ? " …" : "")
                    }
                }, onSpeaking: { [weak self] on in
                    Task { @MainActor in
                        guard let self, self.isRecording else { return }
                        self.gigaSpeaking = on
                        self.text = on ? Self.join(self.gigaText, "…") : self.gigaText
                    }
                })
            } else {
                Diagnostics.log("заметка: GigaAM не загрузилась, пишем средствами iOS")
                useGiga = false
                if let e = await Self.requestPermissions() { error = e; cleanup(); return }
            }
        }
        // затем — новый движок iOS 26, если в нём есть русский; иначе прежнее распознавание
        var modern = false
        if !useGiga, let loc = await Self.modernLocale() { modern = await startModern(loc, inputFormat: format) }
        if !useGiga && !modern {
            guard let recognizer, recognizer.isAvailable else { error = "Распознавание русской речи сейчас недоступно."; cleanup(); return }
        }
        engineName = useGiga ? "GigaAM" : modern ? "новая модель iOS 26" : "прежняя модель iOS"
        input.removeTap(onBus: 0)
        let box = self.box
        let feeder = self.feeder
        let giga = self.giga
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            if let giga { giga.feed(buffer) } else if let feeder { feeder.feed(buffer) } else { box.append(buffer) }
            let lvl = Self.rms(buffer)
            Task { @MainActor in self?.level = lvl }
        }
        engine.prepare()
        do { try engine.start() } catch { self.error = "Микрофон не запустился."; cleanup(); return }
        if !modern && !useGiga { startRecognition() }
        startedAt = Date()
        isRecording = true
        tick = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.elapsed = Date().timeIntervalSince(self.startedAt)
                self.level *= 0.85
            }
        }
        UIApplication.shared.isIdleTimerDisabled = true
        Diagnostics.log("заметка: запись началась (\(engineName))")
    }

    /// Новый отрезок распознавания. iOS заканчивает распознавание после паузы в речи —
    /// раньше на этом запись по сути обрывалась и сохранялись только кусочки.
    /// Теперь сказанное сохраняется, а распознавание тут же продолжается дальше.
    private func startRecognition() {
        guard let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        // «точнее через сервер Apple» — русский там распознаётся заметно лучше, чем на телефоне
        if recognizer.supportsOnDeviceRecognition && !Self.useServer { req.requiresOnDeviceRecognition = true }
        request = req
        box.set(req)
        lastPartial = ""
        task = recognizer.recognitionTask(with: req) { [weak self] result, err in
            Task { @MainActor in
                guard let self, req === self.request else { return }
                if let r = result {
                    let t = r.bestTranscription.formattedString
                    // распознаватель сам начал фразу заново (после паузы) — прошлую фразу не терять
                    if !self.lastPartial.isEmpty, !t.isEmpty, t.count < self.lastPartial.count,
                       !t.lowercased().hasPrefix(String(self.lastPartial.lowercased().prefix(6))) {
                        self.commit(self.lastPartial)
                    }
                    self.lastPartial = t
                    self.text = Self.join(self.committed, t)
                    if r.isFinal {
                        self.commit(t)
                        if self.isRecording { self.startRecognition() }   // слушаем дальше
                    }
                } else if err != nil {
                    self.commit(self.lastPartial)
                    if self.isRecording { self.startRecognition() }
                }
            }
        }
    }
    private func commit(_ t: String) {
        var s = t.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        // пауза в речи = конец предложения: точка в конце прошлой фразы и заглавная буква у новой
        if !committed.isEmpty {
            if let last = committed.last, !".!?…:;".contains(last) { committed += "." }
            s = s.prefix(1).uppercased() + s.dropFirst()
        }
        if let last = s.last, !".!?…:;,".contains(last), !isRecording { s += "." }
        committed = Self.join(committed, s)
        lastPartial = ""
        text = committed
    }
    private static func join(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }

    /// Остановить запись и вернуть итоговый текст (дождавшись последних слов)
    func stop() async -> String {
        guard isRecording else { return text }
        isRecording = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        var result: String
        if let g = giga {
            preparing = "Дораспознаю последнюю фразу…"
            result = await withCheckedContinuation { c in g.finish { c.resume(returning: $0) } }
            preparing = nil
            text = result
        } else if let an = analyzer {
            feeder?.finish()
            try? await an.finalizeAndFinishThroughEndOfInput()      // дописать последние слова
            let rt = resultsTask
            _ = await withTaskGroup(of: Void.self) { g in             // ждём результаты, но не дольше 2 с
                g.addTask { await rt?.value }
                g.addTask { try? await Task.sleep(for: .seconds(2)) }
                await g.next(); g.cancelAll()
            }
            result = Self.join(finalized, volatile)
        } else {
            request?.endAudio()
            try? await Task.sleep(for: .milliseconds(900))        // распознаватель дописывает хвост
            result = Self.join(committed, lastPartial)
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        cleanup()
        Diagnostics.log("заметка: запись остановлена, \(result.count) зн.")
        return result
    }

    func cancel() {
        giga?.cancel()
        isRecording = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        cleanup()
    }

    private func cleanup() {
        task?.cancel(); task = nil
        request = nil
        box.set(nil)
        feeder?.finish(); feeder = nil
        resultsTask?.cancel(); resultsTask = nil
        if let an = analyzer { Task { await an.cancelAndFinishNow() } }
        analyzer = nil
        giga = nil
        preparing = nil
        tick?.invalidate(); tick = nil
        level = 0
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let ch = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let db = 20 * log10(max(sqrt(sum / Float(n)), 0.000_01))
        return max(0, min(1, (db + 50) / 45))                  // −50 дБ…−5 дБ → 0…1
    }
}

// MARK: - Панель записи: красная кнопка Rec/Stop, таймер, мигающая точка, индикатор голоса, текст

struct VoiceRecorderPanel: View {
    @ObservedObject var recorder: VoiceRecorder
    var hint: String = "Нажмите и говорите. Нажмите ещё раз — заметка сохранится."
    var showOffer: Bool = true              // предложить скачать GigaAM (в настройках есть свой раздел)
    let onFinish: (String, Int) -> Void

    @State private var blink = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 18) {
                Button {
                    Task {
                        if recorder.isRecording {
                            let secs = Int(recorder.elapsed)
                            let t = await recorder.stop()
                            onFinish(t, secs)
                        } else {
                            await recorder.start()
                        }
                    }
                } label: {
                    ZStack {
                        Circle().fill(Color.red).frame(width: 68, height: 68)
                            .shadow(color: .red.opacity(recorder.isRecording ? 0.5 : 0.2), radius: recorder.isRecording ? 12 : 4)
                        if recorder.isRecording {
                            RoundedRectangle(cornerRadius: 5).fill(.white).frame(width: 24, height: 24)
                        } else {
                            Text("REC").font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recorder.isRecording ? "Остановить запись" : "Начать запись")

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(Color.red).frame(width: 9, height: 9)
                            .opacity(recorder.isRecording ? (blink ? 1 : 0.15) : 0.25)
                            .animation(recorder.isRecording ? .easeInOut(duration: 0.6).repeatForever() : .default, value: blink)
                        Text(Self.clock(recorder.elapsed))
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                    LevelBars(level: recorder.isRecording ? recorder.level : 0)
                        .frame(height: 22)
                }
                Spacer(minLength: 0)
            }
            if !recorder.text.isEmpty {
                ScrollView {
                    Text(recorder.text).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
            } else {
                Text(recorder.error ?? recorder.preparing ?? hint)
                    .font(.footnote)
                    .foregroundStyle(recorder.error == nil ? Color.secondary : Color.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showOffer && !recorder.isRecording {
                GigaAMOffer()
            }
        }
        .onChange(of: recorder.isRecording) { _, on in blink = on }
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Индикатор голоса — столбики, которые «прыгают» под громкость
struct LevelBars: View {
    let level: Float
    private let count = 18
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                let shape = 0.35 + 0.65 * sin(Double(i) / Double(count - 1) * .pi)
                let h = max(0.12, Double(level) * shape)
                Capsule()
                    .fill(level > 0.02 ? Color.red.opacity(0.85) : Color.secondary.opacity(0.35))
                    .frame(width: 4)
                    .frame(maxHeight: .infinity)
                    .scaleEffect(x: 1, y: h, anchor: .center)
            }
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

// MARK: - Окошко записи в режиме чтения

struct VoiceNoteSheet: View {
    @StateObject private var recorder = VoiceRecorder()
    let onSave: (String, Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Голосовая заметка").font(.headline)
            VoiceRecorderPanel(recorder: recorder) { text, secs in
                if !text.isEmpty { onSave(text, secs) }
                dismiss()
            }
        }
        .padding(20)
        .task { await recorder.start() }                 // открыли — запись сразу пошла
        .onDisappear { if recorder.isRecording { recorder.cancel() } }
    }
}

// MARK: - Заметки к книге: копировать одну или все сразу

struct VoiceNotesListView: View {
    @EnvironmentObject var store: Store
    let bookID: UUID
    var onOpen: ((VoiceNote) -> Void)? = nil
    /// где сейчас читаем — тогда сверху есть запись новой заметки к этой странице
    var recordPlace: (chapter: Int, offset: Int, label: String)? = nil
    @State private var copied: UUID?
    @State private var copiedAll = false
    @StateObject private var recorder = VoiceRecorder()
    @State private var justSaved = false

    private var notes: [VoiceNote] {
        store.voiceNotes.filter { $0.bookID == bookID }.sorted { ($0.chapter, $0.offset, $0.createdAt) < ($1.chapter, $1.offset, $1.createdAt) }
    }
    private var allText: String {
        let title = store.book(bookID)?.title ?? notes.first?.bookTitle ?? ""
        let body = notes.map { n in
            "[\(n.pageLabel), \(n.createdAt.formatted(.dateTime.day().month().hour().minute()))]\n\(n.text)"
        }.joined(separator: "\n\n")
        var out = "Мои мысли при чтении книги «\(title)»\n\n" + body
        if let r = store.book(bookID)?.reflection { out += "\n\nМоя рефлексия о книге:\n" + r }
        return out
    }

    var body: some View {
        List {
            if let place = recordPlace {
                Section {
                    VoiceRecorderPanel(recorder: recorder,
                                       hint: justSaved ? "Заметка сохранена ✓ Можно надиктовать следующую." : "Нажмите REC и говорите. Нажмите ещё раз — мысль сохранится к странице (\(place.label)).") { text, secs in
                        guard !text.isEmpty else { return }
                        store.addVoiceNote(VoiceNote(bookID: bookID, bookTitle: store.book(bookID)?.title ?? "",
                                                     chapter: place.chapter, offset: place.offset,
                                                     pageLabel: place.label, text: text, seconds: secs))
                        justSaved = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    .padding(.vertical, 6)
                } header: { Text("Новая мысль") }
                .listRowBackground(GlassRow.color)
            }
            if let r = store.book(bookID)?.reflection {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(r).font(.custom("Literata-Regular", size: 17)).textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = r
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        } label: { Label("Копировать", systemImage: "doc.on.doc").font(.subheadline) }
                            .buttonStyle(.borderless).tint(.green)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.green.opacity(0.10))
                } header: { Label("Моя рефлексия", systemImage: "sparkles") }
            }
            Section {
            ForEach(notes) { n in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(n.pageLabel, systemImage: "mic.fill").font(.caption.weight(.semibold)).foregroundStyle(.green)
                        Spacer()
                        Text(n.createdAt.formatted(.dateTime.day().month().hour().minute())).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(n.text).font(.body).textSelection(.enabled)
                    HStack(spacing: 16) {
                        Button {
                            UIPasteboard.general.string = n.text
                            copied = n.id
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        } label: {
                            Label(copied == n.id ? "Скопировано" : "Копировать", systemImage: copied == n.id ? "checkmark" : "doc.on.doc")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        if let onOpen {
                            Button { onOpen(n) } label: { Label("К странице", systemImage: "book").font(.subheadline) }
                                .buttonStyle(.borderless)
                        }
                    }
                    .tint(.green)
                }
                .padding(.vertical, 4)
                .swipeActions {
                    Button(role: .destructive) { store.deleteVoiceNote(n) } label: { Label("Удалить", systemImage: "trash") }
                }
            }
            } header: { if !notes.isEmpty { Text("Мои заметки · \(notes.count)") } }
            .listRowBackground(GlassRow.color)
        }
        .onDisappear { if recorder.isRecording { recorder.cancel() } }
        .overlay {
            if notes.isEmpty && recordPlace == nil && store.book(bookID)?.reflection == nil {
                ContentUnavailableView("Заметок пока нет", systemImage: "mic",
                                       description: Text("Во время чтения откройте меню и нажмите 🎤, чтобы надиктовать мысль."))
            }
        }
        .scrollContentBackground(.hidden)                // стеклянный фон окна
        .navigationTitle("Голосовые заметки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !notes.isEmpty || store.book(bookID)?.reflection != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UIPasteboard.general.string = allText
                        copiedAll = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        Label(copiedAll ? "Скопировано" : "Копировать всё", systemImage: copiedAll ? "checkmark" : "doc.on.doc.fill")
                    }
                    .tint(.green)
                }
            }
        }
    }
}

// MARK: - Настройки: включить заметки и проверить запись

struct VoiceNotesSettingsView: View {
    @Binding var enabled: Bool
    @StateObject private var recorder = VoiceRecorder()
    @State private var lastTest = ""
    @State private var modernLocale: Locale?
    @State private var modernReady = false
    @State private var checked = false
    @State private var downloading = false
    @State private var modernStatusError: String?
    @State private var server = VoiceRecorder.useServer
    @ObservedObject private var giga = GigaAMStore.shared
    private var modernStatus: String {
        if giga.active { return "GigaAM (Сбер), на телефоне" }
        if !checked { return "проверяю…" }
        if modernLocale == nil { return server || !VoiceRecorder.onDevice ? "iOS, сервер Apple" : "iOS, на телефоне" }
        return modernReady ? "новая iOS 26 — загружена" : "новая iOS 26 — не загружена"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Голосовые заметки", isOn: $enabled)
            } footer: {
                Text("Если выключить, язычок записи в книге и раздел заметок пропадут. Сохранённые заметки останутся.")
            }
            .listRowBackground(GlassRow.color)
            GigaAMSection()
            Section("Проверка записи") {
                VoiceRecorderPanel(recorder: recorder, hint: "Нажмите REC и скажите пару фраз — проверим микрофон и распознавание.", showOffer: false) { text, _ in
                    lastTest = text.isEmpty ? "Ничего не распознано — попробуйте говорить чуть громче." : text
                }
                .padding(.vertical, 6)
                if !lastTest.isEmpty && !recorder.isRecording {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Распознано:").font(.caption).foregroundStyle(.secondary)
                        Text(lastTest)
                    }
                }
            }
            .listRowBackground(GlassRow.color)
            Section {
                LabeledContent("Модель", value: modernStatus)
                Toggle("Точнее — через сервер Apple", isOn: $server)
                    .onChange(of: server) { _, v in VoiceRecorder.useServer = v }
                if modernLocale != nil && !modernReady {
                    Button(downloading ? "Загружаю…" : "Загрузить модель речи") {
                        guard let l = modernLocale else { return }
                        downloading = true
                        Task {
                            do { try await VoiceRecorder.downloadModern(l); modernReady = true }
                            catch { modernStatusError = error.localizedDescription }
                            downloading = false
                        }
                    }
                    .disabled(downloading)
                    .tint(.green)
                }
                if let e = modernStatusError { Text(e).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("Распознавание речи")
            } footer: {
                Text("«Через сервер Apple»: запись отправляется на распознавание в Apple — русский текст получается заметно точнее, с нормальными знаками препинания. Нужен интернет. Если выключено — распознавание прямо на телефоне, без интернета, но хуже.\n\nЕсли в новой модели iOS 26 появится русский, приложение переключится на неё само.")
            }
            .listRowBackground(GlassRow.color)
        }
        .scrollContentBackground(.hidden)                // стеклянный фон окна
        .navigationTitle("Голосовые заметки")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            modernLocale = await VoiceRecorder.modernLocale()
            if let l = modernLocale { modernReady = await VoiceRecorder.modernInstalled(l) }
            checked = true
        }
        .onDisappear { if recorder.isRecording { recorder.cancel() } }
    }
}

// MARK: - «Вы прочитали книгу!»: статистика по книге и «Моя рефлексия»

struct FinishedBookView: View {
    @EnvironmentObject var store: Store
    let bookID: UUID
    var liveSeconds: Int = 0
    @State private var reflection = ""
    @State private var saved = false
    @StateObject private var dictation = VoiceRecorder()
    @State private var dictationBase = ""
    @FocusState private var editing: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let book = store.book(bookID)
        let mine = store.sessions.filter { $0.bookID == bookID }
        let total = mine.reduce(0) { $0 + $1.seconds } + liveSeconds
        let days = ReadingDays.count(store.sessions, book: bookID)
        let first = mine.map(\.start).min()
        let pages = mine.reduce(0) { $0 + $1.pages }
        let quotes = store.quotes.filter { $0.bookID == bookID }.count
        let notes = store.voiceNotes.filter { $0.bookID == bookID }.count
        return NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Text("📖").font(.system(size: 64))
                        Text("Вы прочитали книгу!").font(.custom("Literata-Bold", size: 30)).multilineTextAlignment(.center)
                        if let b = book {
                            Text("«\(b.title)»").font(.custom("Literata-Regular", size: 19)).multilineTextAlignment(.center)
                            if !b.author.isEmpty { Text(b.author).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(.top, 10)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        stat(TocView.duration(total), "за чтением")
                        stat("\(days)", "дней чтения")
                        if let first {
                            let span = (Calendar.current.dateComponents([.day], from: ReadingDays.day(first), to: ReadingDays.day(Date())).day ?? 0) + 1
                            stat("\(span)", "дней от начала")
                        }
                        stat("\(pages)", "страниц прочитано")
                        if days > 0 { stat(TocView.duration(total / max(1, days)), "в среднем в день") }
                        stat("\(quotes)", "цитат")
                        if notes > 0 { stat("\(notes)", "голосовых заметок") }
                    }
                    if let first {
                        Text("Читали с \(first.formatted(.dateTime.day().month().year())) по \(Date().formatted(.dateTime.day().month().year()))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Моя рефлексия").font(.headline)
                        Text("Впечатления и мысли о книге — сохранятся в «Цитатах» отдельным блоком.")
                            .font(.footnote).foregroundStyle(.secondary)
                        TextEditor(text: $reflection)
                            .focused($editing)
                            .frame(minHeight: 150)
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        // диктовка: нажали — говорите, текст сразу появляется в поле; нажали ещё раз — готово
                        HStack(spacing: 12) {
                            Button {
                                Task {
                                    if dictation.isRecording {
                                        _ = await dictation.stop()
                                    } else {
                                        editing = false
                                        dictationBase = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
                                        await dictation.start()
                                    }
                                }
                            } label: {
                                Label(dictation.isRecording ? "Стоп" : "Надиктовать",
                                      systemImage: dictation.isRecording ? "stop.fill" : "mic.fill")
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                            }
                            .buttonStyle(.glass)
                            .tint(dictation.isRecording ? .red : .green)
                            if dictation.isRecording {
                                Circle().fill(Color.red).frame(width: 8, height: 8)
                                Text(VoiceRecorderPanel.clock(dictation.elapsed)).monospacedDigit()
                                LevelBars(level: dictation.level).frame(height: 20)
                            }
                        }
                        if let e = dictation.error { Text(e).font(.footnote).foregroundStyle(.red) }
                        Button {
                            store.setReflection(reflection, for: bookID)
                            saved = true
                            editing = false
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        } label: {
                            Text(saved ? "Сохранено ✓" : "Сохранить рефлексию").frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.green)
                        .disabled(reflection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(20)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        if !reflection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { store.setReflection(reflection, for: bookID) }
                        dismiss()
                    }
                    .tint(.green)
                }
            }
        }
        .overlay { ConfettiBurst().allowsHitTesting(false).ignoresSafeArea() }
        .onAppear { reflection = store.book(bookID)?.reflection ?? "" }
        .onChange(of: dictation.text) { _, t in
            guard dictation.isRecording || !t.isEmpty else { return }
            reflection = dictationBase.isEmpty ? t : dictationBase + "\n" + t
            saved = false
        }
        .onDisappear { if dictation.isRecording { dictation.cancel() } }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title3.weight(.bold))
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}


// MARK: - Конфетти: короткий разноцветный «взрыв» при открытии окна итогов

struct ConfettiBurst: UIViewRepresentable {
    func makeUIView(context: Context) -> ConfettiView { ConfettiView() }
    func updateUIView(_ v: ConfettiView, context: Context) {}
}

final class ConfettiView: UIView {
    private var fired = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !fired, bounds.width > 0 else { return }
        fired = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.burst() }
    }

    private func burst() {
        let colors: [UIColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple, .systemPink]
        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height * 0.22)
        emitter.emitterShape = .point
        emitter.emitterSize = CGSize(width: 1, height: 1)
        emitter.renderMode = .unordered
        emitter.emitterCells = colors.flatMap { c in [cell(c, rect: true), cell(c, rect: false)] }
        emitter.beginTime = CACurrentMediaTime()
        layer.addSublayer(emitter)
        // короткий выброс — и всё, конфетти разлетаются и падают
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { emitter.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { emitter.removeFromSuperlayer() }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func cell(_ color: UIColor, rect: Bool) -> CAEmitterCell {
        let c = CAEmitterCell()
        c.contents = Self.piece(rect: rect).cgImage
        c.color = color.cgColor
        c.birthRate = 22
        c.lifetime = 4.5
        c.velocity = 330
        c.velocityRange = 150
        c.emissionLongitude = -.pi / 2          // вверх
        c.emissionRange = .pi * 0.9             // веером во все стороны
        c.yAcceleration = 380                   // и падают вниз
        c.spin = 3.5
        c.spinRange = 6
        c.scale = 0.55
        c.scaleRange = 0.3
        c.alphaSpeed = -0.2
        return c
    }

    private static func piece(rect: Bool) -> UIImage {
        let size = rect ? CGSize(width: 14, height: 7) : CGSize(width: 9, height: 9)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill()
            if rect { ctx.fill(CGRect(origin: .zero, size: size)) }
            else { UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill() }
        }
    }
}


/// Звук с микрофона → формат, который ждёт новый движок, → в его поток
final class AnalyzerFeeder: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    init(converter: AVAudioConverter, format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
        self.converter = converter; self.format = format; self.continuation = continuation
    }
    private final class Once: @unchecked Sendable { var given = false }
    func feed(_ buffer: AVAudioPCMBuffer) {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { return }
        let once = Once()
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if once.given { status.pointee = .noDataNow; return nil }
            once.given = true
            status.pointee = .haveData
            return buffer
        }
        if err == nil, out.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: out)) }
    }
    func finish() { continuation.finish() }
}

/// Звук с микрофона приходит в своём потоке — передаём его текущему запросу распознавания под замком
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var req: SFSpeechAudioBufferRecognitionRequest?
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); req = r; lock.unlock() }
    func append(_ b: AVAudioPCMBuffer) { lock.lock(); let r = req; lock.unlock(); r?.append(b) }
}
