import AVFoundation
import Foundation

struct FFmpegMediaInfo: Sendable {
    let duration: TimeInterval?
    let videoCodec: String?
    let audioCodec: String?
    let width: Int?
    let height: Int?

    // AV1 can be muxed into MP4 but AVFoundation often hangs probing it on macOS.
    // Transcode AV1 to H.264 instead of remuxing.
    private static let remuxableVideoCodecs: Set<String> = ["h264", "hevc", "mpeg4"]
    private static let remuxableAudioCodecs: Set<String> = ["aac", "mp3", "ac3", "eac3", "alac"]

    /// We can produce an MP4 without re-encoding the (expensive) video stream whenever the
    /// video codec is MP4-compatible. Incompatible audio (Opus/Vorbis/etc.) is cheap to
    /// transcode separately, so it does not disqualify the fast path.
    var canRemuxToMP4: Bool {
        if let videoCodec {
            return Self.remuxableVideoCodecs.contains(videoCodec)
        }
        // Audio-only container: remuxable if the audio is MP4-compatible.
        if let audioCodec {
            return Self.remuxableAudioCodecs.contains(audioCodec)
        }
        return false
    }

    /// True when the video can be copied but the audio must be re-encoded to AAC.
    var audioNeedsTranscode: Bool {
        guard let audioCodec else { return false }
        return !Self.remuxableAudioCodecs.contains(audioCodec)
    }

    var needsTranscode: Bool {
        !canRemuxToMP4
    }
}

enum FFmpegProbe {
    static func isPlayable(url: URL, timeout: TimeInterval = 10) async -> Bool {
        await withCheckedContinuation { continuation in
            final class Waiter: @unchecked Sendable {
                private let lock = NSLock()
                private var finished = false

                func finish(_ value: Bool, continuation: CheckedContinuation<Bool, Never>) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !finished else { return }
                    finished = true
                    continuation.resume(returning: value)
                }
            }

            let waiter = Waiter()

            Task {
                let asset = AVURLAsset(url: url)
                let playable = (try? await asset.load(.isPlayable)) ?? false
                waiter.finish(playable, continuation: continuation)
            }

            Task {
                try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0.5) * 1_000_000_000))
                waiter.finish(false, continuation: continuation)
            }
        }
    }

    static func encodedDuration(of url: URL) async -> TimeInterval? {
        guard let ffprobe = FFmpegLocator.ffprobePath else { return nil }

        let arguments = ffprobeArguments(for: url, extra: [
            "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            url.path,
        ])

        guard let output = await ProcessRunner.nonemptyText(executable: ffprobe, arguments: arguments),
              let parsed = TimeInterval(output),
              parsed.isFinite, parsed > 0 else {
            return nil
        }
        return parsed
    }

    static func probe(url: URL) async -> FFmpegMediaInfo? {
        guard let ffprobe = FFmpegLocator.ffprobePath else { return nil }

        let arguments = ffprobeArguments(for: url, extra: [
            "-v", "quiet",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            url.path,
        ])

        guard let output = await ProcessRunner.nonemptyText(executable: ffprobe, arguments: arguments),
              let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        var duration: TimeInterval?
        if let format = json["format"] as? [String: Any],
           let durationString = format["duration"] as? String,
           let parsed = TimeInterval(durationString),
           parsed.isFinite, parsed > 0 {
            duration = parsed
        }

        var videoCodec: String?
        var audioCodec: String?
        var width: Int?
        var height: Int?

        if let streams = json["streams"] as? [[String: Any]] {
            for stream in streams {
                guard let type = stream["codec_type"] as? String,
                      let codec = stream["codec_name"] as? String else { continue }
                switch type {
                case "video" where videoCodec == nil:
                    videoCodec = codec
                    if let w = stream["width"] as? Int { width = w }
                    if let h = stream["height"] as? Int { height = h }
                case "audio" where audioCodec == nil:
                    audioCodec = codec
                default:
                    break
                }
            }
        }

        return FFmpegMediaInfo(
            duration: duration,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            width: width,
            height: height
        )
    }

    private static func ffprobeArguments(for url: URL, extra: [String]) -> [String] {
        if NetworkVolume.isNetworkURL(url) {
            return ["-probesize", "5000000", "-analyzeduration", "5000000"] + extra
        }
        return extra
    }
}