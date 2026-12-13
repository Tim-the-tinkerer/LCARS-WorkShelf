import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum LCARSAudio {
    static let allowedExtensions: Set<String> = [
        "m4a", "mp3", "wav", "aac", "aiff", "aif", "caf",
    ]

    private static let audioPattern: NSRegularExpression = {
        try! NSRegularExpression(pattern: #"!audio\[([^\]]*)\]\(([^)]+)\)"#)
    }()

    static func isAudioSource(_ source: String) -> Bool {
        allowedExtensions.contains(URL(fileURLWithPath: source).pathExtension.lowercased())
    }

    static func sources(in markdown: String) -> [(alt: String, source: String)] {
        let range = NSRange(markdown.startIndex..., in: markdown)
        var found: [(String, String)] = []
        for match in audioPattern.matches(in: markdown, range: range) {
            guard let alt = Range(match.range(at: 1), in: markdown),
                  let src = Range(match.range(at: 2), in: markdown) else { continue }
            let source = String(markdown[src]).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            found.append((String(markdown[alt]), source))
        }
        for source in LCARSMedia.sources(in: markdown) where isAudioSource(source) {
            if !found.contains(where: { $0.1 == source }) {
                found.append(("AUDIO LOG", source))
            }
        }
        return found
    }

    static func localFilenames(in markdown: String) -> [String] {
        sources(in: markdown).compactMap { LCARSMedia.safeFilename(for: $0.source) }
    }

    static func importFile(at url: URL, alt: String? = nil) throws -> ImportedVisual {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { throw LCARSMedia.MediaError.unsupported }
        try FileManager.default.createDirectory(at: CloudVault.mediaURL, withIntermediateDirectories: true)
        if url.standardizedFileURL.deletingLastPathComponent() == CloudVault.mediaURL.standardizedFileURL {
            return ImportedVisual(reference: "media/\(url.lastPathComponent)", alt: LCARSMedia.sanitizeAlt(alt ?? url.deletingPathExtension().lastPathComponent))
        }
        let data = try Data(contentsOf: url)
        let name = UUID().uuidString.lowercased() + "." + ext
        try CloudVault.writeFile(data, to: CloudVault.mediaURL.appendingPathComponent(name))
        return ImportedVisual(
            reference: "media/\(name)",
            alt: LCARSMedia.sanitizeAlt(alt ?? url.deletingPathExtension().lastPathComponent)
        )
    }

    static func markdown(for visual: ImportedVisual) -> String {
        "!audio[\(visual.alt)](\(visual.reference))"
    }

    static func fileURL(for source: String) -> URL? {
        if let remote = LCARSMedia.remoteURL(for: source) { return remote }
        guard let filename = LCARSMedia.safeFilename(for: source) else { return nil }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        CloudVault.ensureLocal(url)
        return CloudVault.itemExists(url) ? url : nil
    }

    static func mime(for filename: String) -> String {
        switch URL(fileURLWithPath: filename).pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "aiff", "aif": return "audio/aiff"
        case "caf": return "audio/x-caf"
        default: return "audio/mp4"
        }
    }
}

@MainActor
final class AudioLogSession: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    static let shared = AudioLogSession()

    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var level: Float = 0
    @Published private(set) var playingSource: String?
    @Published private(set) var playElapsed: TimeInterval = 0
    @Published private(set) var playDuration: TimeInterval = 0
    @Published var lastError: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var recordURL: URL?
    private var durationCache: [String: TimeInterval] = [:]

    var formattedElapsed: String { Self.clock(elapsed) }

    func startRecording() {
        lastError = nil
        requestMicrophone { [weak self] allowed in
            guard let self else { return }
            if allowed {
                self.beginRecording()
            } else {
                self.lastError = "MICROPHONE DENIED"
            }
        }
    }

    func stopRecording() -> URL? {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.updateMeters()
        recorder?.stop()
        let url = recordURL
        recorder = nil
        recordURL = nil
        isRecording = false
        elapsed = 0
        level = 0
        return url
    }

    func togglePlayback(source: String) {
        if playingSource == source {
            stopPlayback()
            return
        }
        play(source: source)
    }

    func play(source: String) {
        stopPlayback()
        guard let url = LCARSAudio.fileURL(for: source) else {
            lastError = "LOG NOT FOUND"
            return
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            player.play()
            self.player = player
            playingSource = source
            playDuration = player.duration
            playElapsed = 0
            startMeter()
        } catch {
            lastError = "PLAYBACK FAULT"
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingSource = nil
        playElapsed = 0
        playDuration = 0
        if !isRecording {
            meterTimer?.invalidate()
            meterTimer = nil
        }
    }

    func duration(of source: String) -> TimeInterval {
        if playingSource == source, playDuration > 0 { return playDuration }
        if let cached = durationCache[source] { return cached }
        guard let url = LCARSAudio.fileURL(for: source),
              let probe = try? AVAudioPlayer(contentsOf: url) else { return 0 }
        durationCache[source] = probe.duration
        return probe.duration
    }

    static func clock(_ time: TimeInterval) -> String {
        let total = max(0, Int(time.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {}

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stopPlayback()
        }
    }

    private func requestMicrophone(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                Task { @MainActor in completion(allowed) }
            }
        default:
            completion(false)
        }
    }

    private func beginRecording() {
        stopPlayback()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcars-log-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else {
                lastError = "RECORDER FAULT"
                return
            }
            self.recorder = recorder
            recordURL = url
            isRecording = true
            elapsed = 0
            lastError = nil
            startMeter()
        } catch {
            lastError = "RECORDER FAULT"
        }
    }

    private func startMeter() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        if let meterTimer {
            RunLoop.main.add(meterTimer, forMode: .common)
        }
    }

    private func tick() {
        if let recorder, isRecording {
            recorder.updateMeters()
            elapsed = recorder.currentTime
            let power = recorder.averagePower(forChannel: 0)
            level = max(0, min(1, (power + 50) / 50))
        }
        if let player, playingSource != nil {
            playElapsed = player.currentTime
            playDuration = player.duration
        }
    }
}
