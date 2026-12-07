import Foundation
import AVFoundation

@MainActor
final class TTSService: NSObject, ObservableObject {
    static let shared = TTSService()

    @Published var isSpeaking = false

    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var fetchTask: Task<Void, Never>?

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggleSpeak(_ text: String, language: Language? = nil) {
        if isSpeaking {
            stop()
            return
        }
        speak(text, language: language)
    }

    func speak(_ text: String, language: Language? = nil) {
        stop()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        let detected = (language == nil || language == .auto) ? Language.detect(from: cleaned) : language!
        let settings = AppSettings.shared

        if settings.useOnlineTTS && cleaned.count <= 220 {
            isSpeaking = true
            fetchTask = Task { [weak self] in
                guard let self else { return }
                if let audioData = await self.fetchOnlineAudio(text: cleaned, language: detected, settings: settings) {
                    if Task.isCancelled { return }
                    do {
                        let player = try AVAudioPlayer(data: audioData)
                        player.delegate = self
                        self.audioPlayer = player
                        if player.play() {
                            return
                        }
                    } catch {
                        // Fall through to native synthesizer
                    }
                }
                if Task.isCancelled { return }
                self.speakOffline(cleaned, language: detected)
            }
        } else {
            speakOffline(cleaned, language: detected)
        }
    }

    func stop() {
        fetchTask?.cancel()
        fetchTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    private func speakOffline(_ text: String, language: Language) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language.bcp47SpeechCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    private func fetchOnlineAudio(text: String, language: Language, settings: AppSettings) async -> Data? {
        let session = settings.makeURLSession(timeout: 5)

        // 1. For English, Youdao dictvoice is fast and accessible directly in mainland China
        if language == .en {
            var comps = URLComponents(string: "https://dict.youdao.com/dictvoice")
            comps?.queryItems = [
                URLQueryItem(name: "audio", value: text),
                URLQueryItem(name: "type", value: "2") // US pronunciation
            ]
            if let url = comps?.url,
               let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               data.count > 512 {
                return data
            }
        }

        // 2. Google Translate TTS (supports all languages, respects optional proxy)
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_tts")
        comps?.queryItems = [
            URLQueryItem(name: "ie", value: "UTF-8"),
            URLQueryItem(name: "client", value: "tw-ob"),
            URLQueryItem(name: "tl", value: language.googleCode),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = comps?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        if let (data, resp) = try? await session.data(for: request),
           let http = resp as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           data.count > 512 {
            return data
        }
        return nil
    }
}

extension TTSService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
        }
    }
}

extension TTSService: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isSpeaking = false
            self?.audioPlayer = nil
        }
    }
}
