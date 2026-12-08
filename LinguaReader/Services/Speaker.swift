import AVFoundation

/// Озвучивание английского текста системным синтезатором речи с учётом настроек голоса.
final class Speaker {
    static let shared = Speaker()

    enum Gender: String, CaseIterable, Identifiable {
        case male, female
        var id: String { rawValue }
        var title: String { self == .male ? "Мужской" : "Женский" }
    }

    static let regions: [(code: String, title: String)] = [
        ("en-US", "США"), ("en-GB", "Великобритания"), ("en-AU", "Австралия"),
        ("en-IE", "Ирландия"), ("en-ZA", "ЮАР"), ("en-IN", "Индия")
    ]

    private let synthesizer = AVSpeechSynthesizer()
    private var configuredSession = false

    private var defaults: UserDefaults { .standard }

    var gender: Gender { Gender(rawValue: defaults.string(forKey: ReaderPrefs.voiceGender) ?? "") ?? .female }
    var rate: Double {
        let value = defaults.double(forKey: ReaderPrefs.voiceRate)
        return value == 0 ? 0.9 : value
    }
    var region: String { defaults.string(forKey: ReaderPrefs.voiceRegion) ?? "en-US" }

    /// Лучший доступный голос для региона и пола.
    func voice(region: String, gender: Gender) -> AVSpeechSynthesisVoice? {
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == region }
        let wanted: AVSpeechSynthesisVoiceGender = gender == .male ? .male : .female
        let sorted = candidates.sorted { $0.quality.rawValue > $1.quality.rawValue }
        return sorted.first { $0.gender == wanted } ?? sorted.first ?? AVSpeechSynthesisVoice(language: region)
    }

    func speak(_ text: String) {
        if !configuredSession {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            configuredSession = true
        }
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(region: region, gender: gender)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
        synthesizer.speak(utterance)
    }
}
