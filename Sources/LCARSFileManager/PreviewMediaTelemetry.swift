import Foundation

struct PlayerPlaybackSnapshot: Equatable {
    let sourceURL: URL?
    let stagedCacheURL: URL?
    let isVideo: Bool
    let playbackBackend: String
    let auxiliaryBackend: String?
    let modeLabel: String?
    let playbackState: String
    let progress: Double
    let transcodeProgress: Double?
    let transcodeProgressLabel: String?
    let isTranscoding: Bool
}

struct PreviewMediaTelemetry: Equatable {
    let isActive: Bool
    let mediaKind: String
    let fileName: String?
    let playbackBackend: String
    let auxiliaryBackend: String?
    let modeLabel: String?
    let sourcePath: String?
    let stagedCachePath: String?
    let transcodeProgress: Double?
    let transcodeProgressLabel: String?
    let videoCodec: String?
    let audioCodec: String?
    let queueTrackLabel: String
    let queueScope: String
    let shuffleLabel: String
    let repeatLabel: String
    let autoAdvanceLabel: String
    let playbackState: String

    static let idle = PreviewMediaTelemetry(
        isActive: false,
        mediaKind: "IDLE",
        fileName: nil,
        playbackBackend: "IDLE",
        auxiliaryBackend: nil,
        modeLabel: nil,
        sourcePath: nil,
        stagedCachePath: nil,
        transcodeProgress: nil,
        transcodeProgressLabel: nil,
        videoCodec: nil,
        audioCodec: nil,
        queueTrackLabel: "—",
        queueScope: "—",
        shuffleLabel: "OFF",
        repeatLabel: "OFF",
        autoAdvanceLabel: "OFF",
        playbackState: "STOPPED"
    )

    var needsFastPoll: Bool {
        isActive && (isTranscodingActive || playbackState == "LOADING" || playbackState == "PLAYING")
    }

    private var isTranscodingActive: Bool {
        transcodeProgress != nil
            || (transcodeProgressLabel?.contains("TRANSCOD") == true)
            || modeLabel?.contains("TRANSCODE") == true
            || modeLabel == "HLS TRANSCODE"
    }

    static func build(
        player: PlayerPlaybackSnapshot,
        videoCodec: String?,
        audioCodec: String?,
        queueTrackLabel: String,
        queueScope: String,
        shuffleEnabled: Bool,
        repeatMode: MediaQueueRepeatMode,
        autoAdvanceEnabled: Bool,
        queueActive: Bool
    ) -> PreviewMediaTelemetry {
        let fileName = player.sourceURL?.lastPathComponent.uppercased()
        let mediaKind: String = if !player.isActive {
            "IDLE"
        } else if player.isVideo {
            "VIDEO"
        } else {
            "AUDIO"
        }

        return PreviewMediaTelemetry(
            isActive: player.isActive,
            mediaKind: mediaKind,
            fileName: fileName,
            playbackBackend: player.playbackBackend,
            auxiliaryBackend: player.auxiliaryBackend,
            modeLabel: player.modeLabel,
            sourcePath: player.sourceURL?.path,
            stagedCachePath: player.stagedCacheURL?.path,
            transcodeProgress: player.transcodeProgress,
            transcodeProgressLabel: player.transcodeProgressLabel,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            queueTrackLabel: queueActive ? "TRACK \(queueTrackLabel)" : "—",
            queueScope: queueActive ? queueScope : "—",
            shuffleLabel: shuffleEnabled ? "ON" : "OFF",
            repeatLabel: repeatMode == .off ? "OFF" : repeatMode.label,
            autoAdvanceLabel: autoAdvanceEnabled ? "ON" : "OFF",
            playbackState: player.playbackState
        )
    }
}

extension PlayerPlaybackSnapshot {
    var isActive: Bool {
        sourceURL != nil || playbackBackend != "IDLE"
    }
}

enum PreviewMediaTelemetryBuilder {
    static func normalizedModeLabel(from message: String?) -> String? {
        guard let message else { return nil }
        let upper = message.uppercased()
        if upper.contains("INLINE") { return "INLINE WEBM" }
        if upper.contains("HLS") { return "HLS TRANSCODE" }
        if upper.contains("REMUX") { return "REMUX" }
        if upper.contains("TRANSCODE") { return "TRANSCODE" }
        if upper.contains("STREAM") { return "STREAM" }
        return upper
    }

    static func parseTranscodePercent(from message: String?) -> Double? {
        guard let message else { return nil }
        guard let range = message.range(of: "TRANSCODING ") else { return nil }
        let tail = String(message[range.upperBound...])
        guard let percentIndex = tail.firstIndex(of: "%") else { return nil }
        let number = tail[..<percentIndex].trimmingCharacters(in: .whitespaces)
        guard let value = Double(number) else { return nil }
        return min(1, max(0, value / 100))
    }
}