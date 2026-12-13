import AppKit
import Foundation

@MainActor
final class LCARSVoiceAnnouncer {
    static let shared = LCARSVoiceAnnouncer()

    private let synthesizer = NSSpeechSynthesizer()

    private init() {
        synthesizer.rate = 210
        let voice = NSSpeechSynthesizer.VoiceName(rawValue: "com.apple.speech.synthesis.voice.samantha")
        synthesizer.setVoice(voice)
    }

    func announce(_ text: String) {
        guard LCARSIdentitySettingsStore.loadVoiceEnabled() else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        synthesizer.stopSpeaking()
        synthesizer.startSpeaking(trimmed)
    }
}