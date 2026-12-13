import AppKit
import Foundation
import Quartz

struct FFmpegPipelineTelemetry: Equatable {
    let isTranscoding: Bool
    let processID: Int32?
    let elapsedSeconds: TimeInterval?
    let estimatedFPS: Double?
    let hlsSegmentCount: Int?

    static let idle = FFmpegPipelineTelemetry(
        isTranscoding: false,
        processID: nil,
        elapsedSeconds: nil,
        estimatedFPS: nil,
        hlsSegmentCount: nil
    )

    var processIDLabel: String {
        guard let processID else { return "—" }
        return "\(processID)"
    }

    var elapsedLabel: String {
        guard let elapsedSeconds else { return "—" }
        let total = Int(elapsedSeconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var estimatedFPSLabel: String {
        guard let estimatedFPS else { return "—" }
        return String(format: "%.1f", estimatedFPS)
    }

    var hlsSegmentCountLabel: String {
        guard let hlsSegmentCount else { return "—" }
        return "\(hlsSegmentCount)"
    }
}

struct MediaPipelineCapabilityMatrix: Equatable {
    let videoToolbox: Bool
    let webmInline: Bool
    let sevenZipArchive: Bool
    let quickLook: Bool
    let finderTrashAPI: Bool
}

enum MediaPipelineVerdict: String, Equatable {
    case playable = "PLAYABLE"
    case needsWebKit = "NEEDS WEBKIT"
    case needsTranscode = "NEEDS TRANSCODE"
    case notMedia = "NOT MEDIA"
    case probeFailed = "PROBE FAILED"
}

struct MediaPipelineTestResult: Equatable {
    let fileName: String
    let verdict: MediaPipelineVerdict
    let detail: String
}

enum MediaPipelineDiagnostics {
    static func capabilityMatrix() -> MediaPipelineCapabilityMatrix {
        MediaPipelineCapabilityMatrix(
            videoToolbox: FFmpegLocator.supportsHardwareH264,
            webmInline: supportsWebMInlinePlayback,
            sevenZipArchive: ArchiveLocator.isAvailable,
            quickLook: QLPreviewPanel.shared() != nil,
            finderTrashAPI: TrashDirectoryLoader.automationStatus().isAuthorized
        )
    }

    /// WKWebView decodes VP8/VP9 WebM inline on macOS without transcoding.
    private static var supportsWebMInlinePlayback: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    static func prefersWebKitVideoPlayback(for url: URL) async -> Bool {
        guard PreviewLoader.prefersWebKitPlayback(url) else { return false }
        if NetworkVolume.isNetworkURL(url) { return true }
        guard let probe = await FFmpegProbe.probe(url: url) else { return true }
        let codec = probe.videoCodec?.lowercased() ?? ""
        return codec == "vp8" || codec == "vp9"
    }

    static func diagnose(url: URL) async -> MediaPipelineTestResult {
        let fileName = url.lastPathComponent.uppercased()

        if PreviewLoader.isVideoFile(url) {
            return await diagnoseVideo(url: url, fileName: fileName)
        }

        if PreviewLoader.isAudioFile(url) {
            return await diagnoseAudio(url: url, fileName: fileName)
        }

        return MediaPipelineTestResult(
            fileName: fileName,
            verdict: .notMedia,
            detail: "SELECT A VIDEO OR AUDIO FILE"
        )
    }

    private static func diagnoseVideo(url: URL, fileName: String) async -> MediaPipelineTestResult {
        if await prefersWebKitVideoPlayback(for: url) {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .needsWebKit,
                detail: "WEBM/OGV VP8/VP9 — INLINE WEBKIT PATH"
            )
        }

        if PreviewLoader.isNativelyPlayableVideo(url) {
            if await FFmpegProbe.isPlayable(url: url) {
                return MediaPipelineTestResult(
                    fileName: fileName,
                    verdict: .playable,
                    detail: "AVPLAYER NATIVE — MP4/MOV/M4V"
                )
            }

            guard FFmpegLocator.isAvailable else {
                return MediaPipelineTestResult(
                    fileName: fileName,
                    verdict: .needsTranscode,
                    detail: "AVPLAYER REJECTED — INSTALL FFMPEG"
                )
            }

            guard let probe = await FFmpegProbe.probe(url: url) else {
                return MediaPipelineTestResult(
                    fileName: fileName,
                    verdict: .probeFailed,
                    detail: "FFPROBE UNABLE TO READ CONTAINER"
                )
            }

            return transcodeVerdict(for: probe, fileName: fileName)
        }

        guard FFmpegLocator.isAvailable else {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .needsTranscode,
                detail: "CONTAINER REQUIRES FFMPEG — NOT INSTALLED"
            )
        }

        guard let probe = await FFmpegProbe.probe(url: url) else {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .probeFailed,
                detail: "FFPROBE UNABLE TO READ CONTAINER"
            )
        }

        return transcodeVerdict(for: probe, fileName: fileName)
    }

    private static func diagnoseAudio(url: URL, fileName: String) async -> MediaPipelineTestResult {
        if PreviewLoader.prefersWebKitAudioPlayback(url) {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .needsWebKit,
                detail: "OGG/OPUS/WMA — INLINE WEBKIT PATH"
            )
        }

        if await FFmpegProbe.isPlayable(url: url) {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .playable,
                detail: "AVPLAYER NATIVE AUDIO"
            )
        }

        guard FFmpegLocator.isAvailable else {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .needsTranscode,
                detail: "AVPLAYER REJECTED — INSTALL FFMPEG"
            )
        }

        guard let probe = await FFmpegProbe.probe(url: url) else {
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .probeFailed,
                detail: "FFPROBE UNABLE TO READ CONTAINER"
            )
        }

        return transcodeVerdict(for: probe, fileName: fileName)
    }

    private static func transcodeVerdict(for probe: FFmpegMediaInfo, fileName: String) -> MediaPipelineTestResult {
        if probe.canRemuxToMP4 {
            let detail = probe.audioNeedsTranscode
                ? "FFMPEG REMUX + AUDIO TRANSCODE"
                : "FFMPEG REMUX TO MP4"
            return MediaPipelineTestResult(
                fileName: fileName,
                verdict: .needsTranscode,
                detail: detail
            )
        }

        let codec = probe.videoCodec?.uppercased() ?? "UNKNOWN"
        return MediaPipelineTestResult(
            fileName: fileName,
            verdict: .needsTranscode,
            detail: "FFMPEG TRANSCODE REQUIRED — \(codec)"
        )
    }
}