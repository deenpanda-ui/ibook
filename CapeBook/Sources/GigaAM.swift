import SwiftUI
import AVFoundation
import SherpaOnnxC

// MARK: - GigaAM v4 (Сбер): скачиваемая модель распознавания русской речи, работает прямо на телефоне.
// Движок — sherpa-onnx. Пока модель не скачана, заметки распознаются стандартными средствами iOS.

@MainActor
final class GigaAMStore: ObservableObject {
    static let shared = GigaAMStore()

    enum State: Equatable {
        case absent                       // не скачана
        case downloading(Double)          // 0…1
        case unpacking
        case ready
        case failed(String)
    }
    @Published private(set) var state: State = .absent

    nonisolated static let modelName = "sherpa-onnx-nemo-transducer-punct-giga-am-v4-ru-en-2026-11-28"
    nonisolated static let modelURL = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/\(modelName).tar.bz2")!
    nonisolated static let vadURL = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx")!
    nonisolated static let approxMB = 167
    /// файлы, которые нужны движку (остальное из архива не сохраняем)
    nonisolated static let files = ["encoder.int8.onnx", "decoder.onnx", "joiner.onnx", "tokens.txt"]

    nonisolated static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("GigaAM-v4", isDirectory: true)
    }
    nonisolated static var isInstalled: Bool {
        (files + ["silero_vad.onnx"]).allSatisfy { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
    }

    /// пользователь может временно вернуться к распознаванию iOS, не удаляя модель
    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "gigaam.enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "gigaam.enabled") }
    }
    /// писать ли заметки через GigaAM прямо сейчас
    var active: Bool { state == .ready && enabled }

    private var downloader: Downloader?

    private init() {
        state = Self.isInstalled ? .ready : .absent
        // модель в памяти занимает ~250 МБ — отпускаем её, когда приложение уходит в фон или iOS просит память
        for n in [UIApplication.didEnterBackgroundNotification, UIApplication.didReceiveMemoryWarningNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in
                GigaAMEngine.unloadIfIdle()
            }
        }
    }

    var sizeOnDisk: String {
        let fm = FileManager.default
        let total = (try? fm.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: [.fileSizeKey]))?
            .compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.reduce(0, +) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
    }

    func download() {
        if case .downloading = state { return }
        if state == .unpacking { return }
        state = .downloading(0)
        Diagnostics.log("GigaAM: начало загрузки")
        let d = Downloader()
        downloader = d
        d.onProgress = { [weak self] p in Task { @MainActor in
            if case .downloading = self?.state { self?.state = .downloading(p) }
        } }
        d.onFinish = { [weak self] file, err in Task { @MainActor in self?.downloaded(file, err) } }
        d.start(Self.modelURL)
    }

    func cancelDownload() {
        downloader?.cancel(); downloader = nil
        state = .absent
    }

    private func downloaded(_ file: URL?, _ err: Error?) {
        downloader = nil
        guard let file else {
            if state == .absent { return }                      // отменили
            let msg = err?.localizedDescription ?? "загрузка не удалась"
            Diagnostics.log("GigaAM: ошибка загрузки: \(msg)")
            state = .failed("Не удалось скачать: \(msg)")
            return
        }
        state = .unpacking
        Task.detached(priority: .userInitiated) {
            let result: String?
            do {
                let fm = FileManager.default
                let tmp = Self.dir.deletingLastPathComponent().appendingPathComponent("GigaAM-v4.partial", isDirectory: true)
                try? fm.removeItem(at: tmp)
                try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                try TarBz2.extract(file, into: tmp, only: Set(Self.files))
                try? fm.removeItem(at: file)
                // детектор пауз (Silero VAD) — маленький файл, без архива
                let (vadTmp, resp) = try await URLSession.shared.download(from: Self.vadURL)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw TarBz2.Failure("VAD: ответ сервера") }
                try fm.moveItem(at: vadTmp, to: tmp.appendingPathComponent("silero_vad.onnx"))
                for f in Self.files where !fm.fileExists(atPath: tmp.appendingPathComponent(f).path) {
                    throw TarBz2.Failure("в архиве нет \(f)")
                }
                try? fm.removeItem(at: Self.dir)
                try fm.moveItem(at: tmp, to: Self.dir)
                var u = Self.dir
                var rv = URLResourceValues(); rv.isExcludedFromBackup = true
                try? u.setResourceValues(rv)
                result = nil
            } catch {
                try? FileManager.default.removeItem(at: file)
                result = error.localizedDescription
            }
            await MainActor.run {
                if let result {
                    Diagnostics.log("GigaAM: ошибка распаковки: \(result)")
                    self.state = .failed("Не удалось установить: \(result)")
                } else {
                    Diagnostics.log("GigaAM: установлена")
                    self.state = .ready
                }
            }
        }
    }

    func delete() {
        GigaAMEngine.unload()
        try? FileManager.default.removeItem(at: Self.dir)
        state = .absent
        Diagnostics.log("GigaAM: удалена")
    }
}

/// Загрузка с прогрессом (URLSession с делегатом)
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var onProgress: ((Double) -> Void)?
    var onFinish: ((URL?, Error?) -> Void)?
    private var session: URLSession?
    private var done = false

    func start(_ url: URL) {
        let s = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session = s
        s.downloadTask(with: url).resume()
    }
    func cancel() { done = true; session?.invalidateAndCancel() }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? Double(totalBytesExpectedToWrite) : Double(GigaAMStore.approxMB) * 1_000_000
        onProgress?(min(1, Double(totalBytesWritten) / total))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // временный файл исчезает после выхода из метода — переносим
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("gigaam.tar.bz2")
        try? FileManager.default.removeItem(at: dest)
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            finish(nil, TarBz2.Failure("ответ сервера \(code)")); return
        }
        do { try FileManager.default.moveItem(at: location, to: dest); finish(dest, nil) }
        catch { finish(nil, error) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(nil, error) }
    }
    private func finish(_ url: URL?, _ err: Error?) {
        guard !done else { return }
        done = true
        onFinish?(url, err)
        session?.finishTasksAndInvalidate()
    }
}

// MARK: - Распаковка .tar.bz2 потоком: bz2 → tar → нужные файлы на диск (весь архив в памяти не держим)

enum TarBz2 {
    struct Failure: LocalizedError {
        let text: String
        init(_ t: String) { text = t }
        var errorDescription: String? { text }
    }

    static func extract(_ archive: URL, into dir: URL, only names: Set<String>) throws {
        guard let input = InputStream(url: archive) else { throw Failure("архив не открылся") }
        input.open(); defer { input.close() }
        let tar = TarWriter(dir: dir, only: names)
        defer { tar.close() }

        var strm = bz_stream()
        guard BZ2_bzDecompressInit(&strm, 0, 0) == BZ_OK else { throw Failure("bz2 init") }
        defer { BZ2_bzDecompressEnd(&strm) }

        let inCap = 1 << 16, outCap = 1 << 18
        let inBuf = UnsafeMutablePointer<CChar>.allocate(capacity: inCap)
        let outBuf = UnsafeMutablePointer<CChar>.allocate(capacity: outCap)
        defer { inBuf.deallocate(); outBuf.deallocate() }

        func readChunk() throws -> Int {
            let n = inBuf.withMemoryRebound(to: UInt8.self, capacity: inCap) { input.read($0, maxLength: inCap) }
            if n < 0 { throw Failure("чтение архива") }
            strm.next_in = inBuf
            strm.avail_in = UInt32(n)
            return n
        }
        var eof = false
        while !tar.done {
            if strm.avail_in == 0 && !eof {
                if try readChunk() == 0 { eof = true }
            }
            strm.next_out = outBuf
            strm.avail_out = UInt32(outCap)
            let rc = BZ2_bzDecompress(&strm)
            let produced = outCap - Int(strm.avail_out)
            if produced > 0 {
                try outBuf.withMemoryRebound(to: UInt8.self, capacity: produced) {
                    try tar.feed(UnsafeBufferPointer(start: $0, count: produced))
                }
            }
            if rc == BZ_STREAM_END {
                // за концом потока может идти ещё один bz2-поток (так пакует pbzip2)
                if strm.avail_in == 0 && !eof {
                    if try readChunk() == 0 { eof = true }
                }
                if strm.avail_in == 0 { break }
                let rest = strm.avail_in, next = strm.next_in
                BZ2_bzDecompressEnd(&strm)
                strm = bz_stream()
                guard BZ2_bzDecompressInit(&strm, 0, 0) == BZ_OK else { throw Failure("bz2 init") }
                strm.next_in = next; strm.avail_in = rest
                continue
            }
            guard rc == BZ_OK else { throw Failure("архив повреждён (bz2 \(rc))") }
            if eof && strm.avail_in == 0 && produced == 0 { throw Failure("архив оборван") }
        }
        if tar.written.isEmpty { throw Failure("пустой архив") }
    }
}

/// Простейший разбор tar (ustar/pax): берём обычные файлы по имени, остальное пропускаем
private final class TarWriter {
    private let dir: URL
    private let only: Set<String>
    private var header = [UInt8]()
    private var remaining = 0          // байт данных текущей записи
    private var padding = 0            // байт выравнивания до 512 после данных
    private var out: FileHandle?
    private var longName: String?
    private(set) var written: [String] = []
    private(set) var done = false

    init(dir: URL, only: Set<String>) { self.dir = dir; self.only = only }

    func close() { try? out?.close(); out = nil }

    func feed(_ data: UnsafeBufferPointer<UInt8>) throws {
        var i = 0
        let n = data.count
        while i < n && !done {
            if remaining > 0 {
                let k = min(remaining, n - i)
                if let out { try out.write(contentsOf: UnsafeBufferPointer(rebasing: data[i..<(i + k)])) }
                else if longName == "\u{0}collect" { paxBuf.append(contentsOf: data[i..<(i + k)]) }
                remaining -= k; i += k
                if remaining == 0 { endEntry() }
                continue
            }
            if padding > 0 {
                let k = min(padding, n - i)
                padding -= k; i += k
                continue
            }
            let k = min(512 - header.count, n - i)
            header.append(contentsOf: data[i..<(i + k)])
            i += k
            if header.count == 512 { try startEntry(); header.removeAll(keepingCapacity: true) }
        }
    }

    private var paxBuf = [UInt8]()
    private var pendingType: UInt8 = 0

    private func startEntry() throws {
        if header.allSatisfy({ $0 == 0 }) { done = true; return }       // конец архива
        func str(_ r: Range<Int>) -> String {
            let bytes = header[r].prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
        let sizeField = str(124..<136).trimmingCharacters(in: .whitespaces)
        let size = Int(sizeField, radix: 8) ?? 0
        let type = header[156]
        var name = str(0..<100)
        let prefix = str(345..<500)
        if str(257..<262) == "ustar", !prefix.isEmpty { name = prefix + "/" + name }
        if let ln = longName, ln != "\u{0}collect" { name = ln; longName = nil }
        remaining = size
        padding = (512 - size % 512) % 512
        pendingType = type

        switch type {
        case UInt8(ascii: "x"), UInt8(ascii: "L"):                        // pax / GNU длинное имя
            longName = "\u{0}collect"; paxBuf.removeAll()
        case UInt8(ascii: "0"), 0:
            let base = (name as NSString).lastPathComponent
            if only.contains(base) {
                let url = dir.appendingPathComponent(base)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                out = try FileHandle(forWritingTo: url)
                written.append(base)
            }
        default: break
        }
        if remaining == 0 { endEntry() }
    }

    private func endEntry() {
        if let o = out { try? o.close(); out = nil }
        if longName == "\u{0}collect" {
            longName = nil
            if pendingType == UInt8(ascii: "L") {
                longName = String(decoding: paxBuf.prefix(while: { $0 != 0 }), as: UTF8.self)
            } else {
                // pax: строки «длина ключ=значение\n»; нужен path
                let text = String(decoding: paxBuf, as: UTF8.self)
                for line in text.split(separator: "\n") {
                    if let r = line.range(of: " path=") { longName = String(line[r.upperBound...]) }
                }
            }
        }
    }
}

// MARK: - Движок: микрофон → 16 кГц → детектор пауз → GigaAM по фразам

final class GigaAMEngine: @unchecked Sendable {
    private static let lock = NSLock()
    private static var cached: GigaAMEngine?

    /// Загрузить (один раз) — это пара секунд, модель ~250 МБ
    static func load() -> GigaAMEngine? {
        lock.lock(); defer { lock.unlock() }
        if let c = cached { return c }
        let e = GigaAMEngine(dir: GigaAMStore.dir)
        cached = e
        return e
    }
    static func unload() {
        lock.lock(); cached = nil; lock.unlock()
    }
    static func unloadIfIdle() {
        lock.lock(); defer { lock.unlock() }
        if let c = cached, !c.busy { cached = nil }
    }
    private var busy = false

    private let recognizer: OpaquePointer
    private let vad: OpaquePointer
    private let queue = DispatchQueue(label: "capebook.gigaam", qos: .userInitiated)
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var pending: [Float] = []
    private var transcript = ""
    private var speaking = false
    /// распознана новая фраза: весь текст записи (вызывается в фоновом потоке)
    private var onText: ((String) -> Void)?
    /// человек сейчас говорит (для «…» в тексте)
    private var onSpeaking: ((Bool) -> Void)?

    private init?(dir: URL) {
        var keep: [UnsafeMutablePointer<CChar>] = []
        defer { keep.forEach { free($0) } }
        func c(_ s: String) -> UnsafePointer<CChar> { let p = strdup(s)!; keep.append(p); return UnsafePointer(p) }

        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16_000
        cfg.feat_config.feature_dim = 80
        cfg.model_config.transducer.encoder = c(dir.appendingPathComponent("encoder.int8.onnx").path)
        cfg.model_config.transducer.decoder = c(dir.appendingPathComponent("decoder.onnx").path)
        cfg.model_config.transducer.joiner = c(dir.appendingPathComponent("joiner.onnx").path)
        cfg.model_config.tokens = c(dir.appendingPathComponent("tokens.txt").path)
        cfg.model_config.num_threads = 2
        cfg.model_config.provider = c("cpu")
        cfg.model_config.model_type = c("nemo_transducer")
        cfg.decoding_method = c("greedy_search")
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        recognizer = r
        guard let v = Self.makeVAD(dir) else { SherpaOnnxDestroyOfflineRecognizer(r); return nil }
        vad = v
    }

    private static func makeVAD(_ dir: URL) -> OpaquePointer? {
        let model = strdup(dir.appendingPathComponent("silero_vad.onnx").path)!
        let cpu = strdup("cpu")!
        defer { free(model); free(cpu) }
        var v = SherpaOnnxVadModelConfig()
        v.silero_vad.model = UnsafePointer(model)
        v.silero_vad.threshold = 0.5
        v.silero_vad.min_silence_duration = 0.6     // пауза, после которой фраза считается законченной
        v.silero_vad.min_speech_duration = 0.25
        v.silero_vad.window_size = 512
        v.silero_vad.max_speech_duration = 20       // очень длинную речь без пауз режем на куски
        v.sample_rate = 16_000
        v.num_threads = 1
        v.provider = UnsafePointer(cpu)
        return SherpaOnnxCreateVoiceActivityDetector(&v, 60)
    }

    deinit {
        SherpaOnnxDestroyOfflineRecognizer(recognizer)
        SherpaOnnxDestroyVoiceActivityDetector(vad)
    }

    /// начало записи: сбросить детектор и подготовить перевод звука в 16 кГц
    func begin(inputFormat: AVAudioFormat, onText: @escaping (String) -> Void, onSpeaking: @escaping (Bool) -> Void) {
        let conv = AVAudioConverter(from: inputFormat, to: target)
        queue.sync {
            busy = true
            converter = conv
            pending.removeAll()
            transcript = ""
            speaking = false
            self.onText = onText
            self.onSpeaking = onSpeaking
            SherpaOnnxVoiceActivityDetectorReset(vad)
        }
    }

    /// запись отменена: ничего не дораспознаём
    func cancel() {
        queue.async { [self] in
            converter = nil; onText = nil; onSpeaking = nil
            pending.removeAll()
            SherpaOnnxVoiceActivityDetectorReset(vad)
            busy = false
        }
    }

    /// звук с микрофона (поток аудио)
    func feed(_ buffer: AVAudioPCMBuffer) {
        guard let samples = convert(buffer), !samples.isEmpty else { return }
        queue.async { [self] in
            pending.append(contentsOf: samples)
            var i = 0
            while pending.count - i >= 512 {
                pending.withUnsafeBufferPointer { p in
                    SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, p.baseAddress! + i, 512)
                }
                i += 512
            }
            if i > 0 { pending.removeFirst(i) }
            let now = SherpaOnnxVoiceActivityDetectorDetected(vad) == 1
            if now != speaking { speaking = now; onSpeaking?(now) }
            drain()
        }
    }

    /// конец записи: дораспознать последнюю фразу; completion — в фоновом потоке
    func finish(_ completion: @escaping (String) -> Void) {
        queue.async { [self] in
            guard converter != nil else { completion(transcript); return }
            if !pending.isEmpty {
                pending.withUnsafeBufferPointer { p in
                    SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, p.baseAddress!, Int32(p.count))
                }
                pending.removeAll()
            }
            SherpaOnnxVoiceActivityDetectorFlush(vad)
            drain()
            onSpeaking?(false)
            converter = nil; onText = nil; onSpeaking = nil
            busy = false
            completion(transcript)
        }
    }

    private func drain() {
        while SherpaOnnxVoiceActivityDetectorEmpty(vad) == 0 {
            guard let seg = SherpaOnnxVoiceActivityDetectorFront(vad) else { break }
            let n = Int(seg.pointee.n)
            if n > 1600, let samples = seg.pointee.samples {            // короче 0,1 с — шум
                let text = decode(samples, n)
                if !text.isEmpty {
                    transcript = transcript.isEmpty ? text : transcript + " " + text
                    onText?(transcript)
                }
            }
            SherpaOnnxDestroySpeechSegment(seg)
            SherpaOnnxVoiceActivityDetectorPop(vad)
        }
    }

    private func decode(_ samples: UnsafePointer<Float>, _ n: Int) -> String {
        guard let stream = SherpaOnnxCreateOfflineStream(recognizer) else { return "" }
        defer { SherpaOnnxDestroyOfflineStream(stream) }
        SherpaOnnxAcceptWaveformOffline(stream, 16_000, samples, Int32(n))
        SherpaOnnxDecodeOfflineStream(recognizer, stream)
        guard let res = SherpaOnnxGetOfflineStreamResult(stream) else { return "" }
        defer { SherpaOnnxDestroyOfflineRecognizerResult(res) }
        guard let t = res.pointee.text else { return "" }
        return String(cString: t).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private final class Once: @unchecked Sendable { var given = false }
    private func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return nil }
        let once = Once()
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if once.given { status.pointee = .noDataNow; return nil }
            once.given = true
            status.pointee = .haveData
            return buffer
        }
        guard err == nil, let ch = out.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: ch, count: Int(out.frameLength)))
    }
}

// MARK: - Карточка в настройках: предложить скачать, прогресс, удалить

struct GigaAMSection: View {
    @ObservedObject var store = GigaAMStore.shared
    @State private var confirmDelete = false

    var body: some View {
        Section {
            switch store.state {
            case .absent, .failed:
                VStack(alignment: .leading, spacing: 6) {
                    Text("GigaAM от Сбера — одна из лучших моделей для русской речи: сама ставит точки, запятые и заглавные буквы. Работает прямо на телефоне, без интернета.")
                        .font(.subheadline)
                    Button {
                        store.download()
                    } label: {
                        Label("Скачать GigaAM (≈\(GigaAMStore.approxMB) МБ)", systemImage: "arrow.down.circle")
                    }
                    .tint(.green)
                    .padding(.top, 2)
                }
                .padding(.vertical, 4)
                if case .failed(let msg) = store.state {
                    Text(msg).font(.footnote).foregroundStyle(.red)
                }
            case .downloading(let p):
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Скачиваю GigaAM…")
                        Spacer()
                        Text("\(Int(p * 100))%").monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: p).tint(.green)
                    Button("Отменить", role: .cancel) { store.cancelDownload() }
                        .font(.footnote)
                }
                .padding(.vertical, 4)
            case .unpacking:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Устанавливаю модель…")
                }
            case .ready:
                Toggle("Распознавать через GigaAM", isOn: $store.enabled)
                LabeledContent("Размер", value: store.sizeOnDisk)
                Button("Удалить GigaAM", role: .destructive) { confirmDelete = true }
            }
        } header: {
            Text("Улучшенная диктовка")
        } footer: {
            Text(footer)
        }
        .listRowBackground(GlassRow.color)
        .confirmationDialog("Удалить модель GigaAM?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { store.delete() }
        } message: {
            Text("Заметки снова будут распознаваться стандартными средствами iOS. Скачать модель можно в любой момент.")
        }
    }

    private var footer: String {
        switch store.state {
        case .ready:
            return store.enabled
                ? "Заметки распознаются моделью GigaAM на телефоне: текст появляется по фразам, после каждой паузы в речи."
                : "GigaAM выключена — заметки распознаются стандартными средствами iOS."
        case .downloading, .unpacking:
            return "Не закрывайте приложение, пока идёт загрузка. Лучше через Wi‑Fi."
        default:
            return "Если не скачивать — диктовка работает как сейчас, стандартными средствами iOS."
        }
    }
}

// MARK: - Предложение под кнопкой записи: «Улучшить диктовку — скачать GigaAM?»

struct GigaAMOffer: View {
    @ObservedObject var store = GigaAMStore.shared
    @AppStorage("gigaam.offerDismissed") private var dismissed = false

    var body: some View {
        switch store.state {
        case .absent where !dismissed:
            VStack(alignment: .leading, spacing: 8) {
                Label("Улучшить диктовку?", systemImage: "waveform.badge.plus").font(.subheadline.weight(.semibold))
                Text("Можно скачать модель GigaAM от Сбера (≈\(GigaAMStore.approxMB) МБ): русская речь распознаётся точнее, с точками и запятыми, без интернета.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Скачать") { store.download() }
                        .buttonStyle(.borderedProminent).tint(.green)
                    Button("Не надо") { dismissed = true }
                        .buttonStyle(.bordered)
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 4) {
                Text("Скачиваю GigaAM… \(Int(p * 100))% — пока пишется как обычно").font(.footnote).foregroundStyle(.secondary)
                ProgressView(value: p).tint(.green)
            }
        case .unpacking:
            Text("Устанавливаю GigaAM…").font(.footnote).foregroundStyle(.secondary)
        case .failed(let msg) where !dismissed:
            VStack(alignment: .leading, spacing: 6) {
                Text(msg).font(.footnote).foregroundStyle(.red)
                HStack {
                    Button("Повторить") { store.download() }.buttonStyle(.bordered).tint(.green)
                    Button("Не надо") { dismissed = true }.buttonStyle(.bordered)
                }
                .font(.footnote)
            }
        default:
            EmptyView()
        }
    }
}
