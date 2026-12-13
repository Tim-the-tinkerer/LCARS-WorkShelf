import LCARSControls
import AVFoundation
import Foundation

enum LCARSSoundEffect {
    case tap(alert: LCARSAlertMode = .nominal)
    case yellowAlert
    case redAlert(looping: Bool = false)
    case acknowledgment
    case standDown

    @MainActor
    func play() {
        guard LCARSIdentitySettingsStore.loadSoundEnabled() else {
            // Still stop a looping klaxon if sound was muted mid-alert.
            if case .standDown = self {
                LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
            }
            return
        }
        switch self {
        case .tap(let alert):
            switch alert {
            case .nominal:
                LCARSSoundPlayer.shared.playSequence([(920, 0.04)])
            case .yellowAlert:
                LCARSSoundPlayer.shared.playSequence([(780, 0.05), (920, 0.04)])
            case .redAlert:
                LCARSSoundPlayer.shared.playSequence([(420, 0.06), (320, 0.05)])
            }
        case .yellowAlert:
            LCARSSoundPlayer.shared.playSequence([(620, 0.07), (840, 0.08)])
        case .redAlert(let looping):
            LCARSSoundPlayer.shared.playRedAlertKlaxon(looping: looping)
        case .acknowledgment:
            LCARSSoundPlayer.shared.playSequence([(740, 0.05), (980, 0.06)])
        case .standDown:
            LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
            LCARSSoundPlayer.shared.playSequence([(880, 0.06), (1040, 0.07), (760, 0.05)])
        }
    }
}

/// Low-latency UI sounds. The red-alert klaxon is preloaded into memory so enter/stand-down
/// does not re-open a 20+ second M4A from disk on the main actor.
@MainActor
final class LCARSSoundPlayer {
    static let shared = LCARSSoundPlayer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var isConfigured = false

    /// Reused player; never recreated per alert when preload succeeds.
    private var klaxonPlayer: AVAudioPlayer?
    private var klaxonData: Data?
    private var isPreloading = false
    private var preloadFinished = false

    private init() {}

    /// Warm the synthesizer engine and decode the klaxon off the critical path.
    func preload() {
        configureIfNeeded()
        guard !preloadFinished, !isPreloading else { return }
        isPreloading = true

        let url = Self.redAlertKlaxonURL
        Task.detached(priority: .utility) {
            let data: Data?
            if let url {
                data = try? Data(contentsOf: url, options: [.mappedIfSafe])
            } else {
                data = nil
            }
            await MainActor.run {
                self.finishKlaxonPreload(data: data)
            }
        }
    }

    private func finishKlaxonPreload(data: Data?) {
        isPreloading = false
        preloadFinished = true
        guard let data, !data.isEmpty else { return }
        klaxonData = data
        if let player = try? AVAudioPlayer(data: data) {
            player.volume = 1.0
            player.prepareToPlay()
            klaxonPlayer = player
        }
    }

    func playRedAlertKlaxon(looping: Bool) {
        // Ensure we have a player — sync load only if preload missed (should be rare).
        if klaxonPlayer == nil {
            ensureKlaxonPlayerSync()
        }
        guard let klaxonPlayer else { return }

        // Restart from the beginning without reloading the file.
        if klaxonPlayer.isPlaying {
            klaxonPlayer.stop()
        }
        klaxonPlayer.currentTime = 0
        klaxonPlayer.numberOfLoops = looping ? -1 : 0
        klaxonPlayer.volume = 1.0
        // prepareToPlay is cheap when already prepared; keep it for cold path.
        if !klaxonPlayer.isPlaying {
            klaxonPlayer.prepareToPlay()
        }
        klaxonPlayer.play()
    }

    private static var redAlertKlaxonURL: URL? {
        LCARSResourceLocator.url(forResource: "red-alert-klaxon", withExtension: "m4a")
    }

    private func ensureKlaxonPlayerSync() {
        if let klaxonData, let player = try? AVAudioPlayer(data: klaxonData) {
            player.prepareToPlay()
            klaxonPlayer = player
            return
        }
        guard let url = Self.redAlertKlaxonURL else { return }
        // Last resort: load once and keep.
        if let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) {
            klaxonData = data
            if let player = try? AVAudioPlayer(data: data) {
                player.prepareToPlay()
                klaxonPlayer = player
            }
        } else if let player = try? AVAudioPlayer(contentsOf: url) {
            player.prepareToPlay()
            klaxonPlayer = player
        }
        preloadFinished = true
    }

    func stopRedAlertKlaxonLoop() {
        guard let klaxonPlayer else { return }
        // Keep the prepared player warm — do not deallocate (avoids reload lag on next alert).
        if klaxonPlayer.isPlaying {
            klaxonPlayer.stop()
        }
        klaxonPlayer.currentTime = 0
    }

    func playSequence(_ tones: [(frequency: Double, duration: TimeInterval)], volume: Float = 0.14) {
        guard !tones.isEmpty else { return }
        configureIfNeeded()
        // Drop any pending scheduled tones so stand-down feels immediate.
        player.stop()
        player.reset()
        scheduleTone(at: 0, tones: tones, volume: volume)
    }

    private func scheduleTone(
        at index: Int,
        tones: [(frequency: Double, duration: TimeInterval)],
        volume: Float
    ) {
        guard tones.indices.contains(index),
              let buffer = makeToneBuffer(
                frequency: tones[index].frequency,
                duration: tones[index].duration,
                volume: volume
              )
        else { return }

        player.scheduleBuffer(buffer) { [weak self] in
            // Hop to main without nesting extra Task overhead when possible.
            DispatchQueue.main.async {
                self?.scheduleTone(at: index + 1, tones: tones, volume: volume)
            }
        }
        if !player.isPlaying {
            player.play()
        }
    }

    private func configureIfNeeded() {
        guard !isConfigured else { return }
        engine.attach(player)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 1.0
        do {
            try engine.start()
            isConfigured = true
        } catch {
            // Leave isConfigured false so a later play can retry.
        }
    }

    private func makeToneBuffer(
        frequency: Double,
        duration: TimeInterval,
        volume: Float
    ) -> AVAudioPCMBuffer? {
        let sampleRate = 44_100.0
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channels = buffer.floatChannelData
        else { return nil }

        buffer.frameLength = frameCount
        for index in 0..<Int(frameCount) {
            let time = Double(index) / sampleRate
            let attack = min(1.0, time * 50)
            let release = min(1.0, (duration - time) * 50)
            let envelope = Float(min(attack, release))
            let sample = sin(2 * .pi * frequency * time)
            channels[0][index] = Float(sample) * envelope * volume
        }
        return buffer
    }
}
