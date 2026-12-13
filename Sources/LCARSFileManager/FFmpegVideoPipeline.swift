import AVFoundation
import Foundation

struct FFmpegPlaybackPreparation: Sendable {
    let playbackURL: URL
    let cleanupURL: URL?
    let duration: TimeInterval?
    let modeLabel: String
    let isLiveTranscode: Bool
}

enum FFmpegPlaybackResult: Sendable {
    case success(FFmpegPlaybackPreparation)
    case failure(String)
}

actor FFmpegVideoPipeline {
    private var process: Process?
    private var mediaServer: LocalMediaServer?
    private var outputURL: URL?
    private var lastErrorSummary: String?
    private var expectedDuration: TimeInterval?
    private var processStartedAt: Date?
    private var hlsDirectory: URL?
    private var lastEstimatedFPS: Double?

    private let minStreamableDuration: TimeInterval = 8.0
    private let targetHLSSegmentDuration = 4
    private let minHLSSegmentsBeforePlayback = 3

    /// Codecs that must be fully transcoded before playback for a stable timeline.
    private static func prefersFullTranscodeBeforePlayback(_ mediaInfo: FFmpegMediaInfo) -> Bool {
        mediaInfo.videoCodec?.lowercased() == "av1"
    }

    var isEncoding: Bool {
        process?.isRunning == true
    }

    func telemetrySnapshot() async -> FFmpegPipelineTelemetry {
        let running = process?.isRunning == true
        let pid = running ? process?.processIdentifier : nil
        let elapsed: TimeInterval? = {
            guard running, let processStartedAt else { return nil }
            return Date().timeIntervalSince(processStartedAt)
        }()
        var hlsSegmentCount: Int?
        if running, let hlsDirectory {
            hlsSegmentCount = await self.segmentCount(in: hlsDirectory)
        }
        return FFmpegPipelineTelemetry(
            isTranscoding: running,
            processID: pid,
            elapsedSeconds: elapsed,
            estimatedFPS: lastEstimatedFPS,
            hlsSegmentCount: hlsSegmentCount
        )
    }

    func preparePlayback(
        source: URL,
        subtitle: URL?,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackResult {
        await stop()

        guard let ffmpeg = FFmpegLocator.ffmpegPath else {
            return .failure("FFMPEG NOT FOUND — INSTALL WITH: BREW INSTALL FFMPEG")
        }

        onStatus("FFMPEG PREPARING...")

        guard let mediaInfo = await FFmpegProbe.probe(url: source) else {
            return .failure("FFMPEG UNABLE TO DECODE FILE")
        }

        expectedDuration = mediaInfo.duration

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcars-transcode-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        } catch {
            return .failure("FFMPEG FAILED — UNABLE TO CREATE TEMP DIRECTORY")
        }

        onStatus("PREPARING PLAYBACK... \(source.lastPathComponent.uppercased())")

        let remuxFirst = mediaInfo.canRemuxToMP4
        if remuxFirst {
            let destination = tempRoot.appendingPathComponent("remux.mp4")
            if let prepared = await runRemuxToFile(
                ffmpeg: ffmpeg,
                source: source,
                destination: destination,
                subtitle: subtitle,
                mediaInfo: mediaInfo,
                onStatus: onStatus
            ) {
                return .success(prepared)
            }
        }

        if mediaInfo.needsTranscode {
            let transcodeDestination = tempRoot.appendingPathComponent("output.mp4")

            // AV1 → full transcode first. Progressive HLS/fragmented MP4 gives AVPlayer a
            // sliding window with unstable timestamps — playback jumps all over the place.
            // A complete MP4 with faststart is smooth and still shows live progress.
            if Self.prefersFullTranscodeBeforePlayback(mediaInfo),
               let prepared = await runTranscodeToFile(
                   ffmpeg: ffmpeg,
                   source: source,
                   destination: transcodeDestination,
                   subtitle: subtitle,
                   mediaInfo: mediaInfo,
                   onStatus: onStatus
               ) {
                return .success(prepared)
            }

            // VP9/… fallback: HLS progressive transcode (sidecar .vtt via preview overlay).
            if let prepared = await startHLSStream(
                ffmpeg: ffmpeg,
                source: source,
                subtitle: subtitle,
                mediaInfo: mediaInfo,
                tempRoot: tempRoot,
                onStatus: onStatus
            ) {
                return .success(prepared)
            }

            if let prepared = await runTranscodeToFile(
                ffmpeg: ffmpeg,
                source: source,
                destination: transcodeDestination,
                subtitle: subtitle,
                mediaInfo: mediaInfo,
                onStatus: onStatus
            ) {
                return .success(prepared)
            }
        }

        try? FileManager.default.removeItem(at: tempRoot)

        let detail = lastErrorSummary ?? "FFMPEG UNABLE TO DECODE FILE"
        return .failure("FFMPEG FAILED — \(detail)")
    }

    func stop() async {
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil

        if let mediaServer {
            await mediaServer.stop()
        }
        mediaServer = nil

        if let outputURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
        outputURL = nil
        lastErrorSummary = nil
        expectedDuration = nil
        processStartedAt = nil
        hlsDirectory = nil
        lastEstimatedFPS = nil
    }

    // MARK: - Playback Strategies

    private func runRemuxToFile(
        ffmpeg: String,
        source: URL,
        destination: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        let label = subtitle == nil ? "FFMPEG REMUX TO MP4..." : "FFMPEG REMUX + SUBS"
        onStatus(label)

        let arguments = remuxArguments(source: source, destination: destination, subtitle: subtitle, mediaInfo: mediaInfo)
        let result = await launchAndWait(ffmpeg: ffmpeg, arguments: arguments, onStatus: onStatus)

        guard result.success, FileManager.default.fileExists(atPath: destination.path) else {
            lastErrorSummary = summarizeFFmpegError(result.errorText) ?? lastErrorSummary
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            return nil
        }

        guard await isPlayable(url: destination) else {
            lastErrorSummary = "REMUX OUTPUT NOT PLAYABLE"
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            return nil
        }

        return await preparedResult(
            fileURL: destination,
            cleanupURL: destination.deletingLastPathComponent(),
            mediaInfo: mediaInfo,
            modeLabel: subtitle == nil ? "FFMPEG REMUX" : "FFMPEG REMUX + SUBS",
            isLiveTranscode: false,
            onStatus: onStatus
        )
    }

    private func startStreamingTranscode(
        ffmpeg: String,
        source: URL,
        destination: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        let label = subtitle == nil ? "FFMPEG PREPARING IN-APP PLAYBACK..." : "FFMPEG IN-APP TRANSCODE + SUBS"
        onStatus(label)

        try? FileManager.default.removeItem(at: destination)

        let arguments = streamingTranscodeArguments(
            source: source,
            destination: destination,
            subtitle: subtitle,
            mediaInfo: mediaInfo
        )

        guard await startBackgroundProcess(ffmpeg: ffmpeg, arguments: arguments, onStatus: onStatus) else {
            return nil
        }

        onStatus("STARTING FFMPEG STREAM...")
        onStatus("BUFFERING STREAM...")

        let ready = await waitForStreamableMP4(
            destination: destination,
            source: source,
            mediaInfo: mediaInfo,
            onStatus: onStatus
        )

        guard ready, await isPlayable(url: destination) else {
            await stop()
            lastErrorSummary = lastErrorSummary ?? "STREAM DID NOT BECOME PLAYABLE"
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            return nil
        }

        let modeLabel = subtitle == nil ? "FFMPEG IN-APP TRANSCODE" : "FFMPEG IN-APP TRANSCODE + SUBS"
        return await preparedResult(
            fileURL: destination,
            cleanupURL: destination.deletingLastPathComponent(),
            mediaInfo: mediaInfo,
            modeLabel: modeLabel,
            isLiveTranscode: true,
            onStatus: onStatus
        )
    }

    private func startHLSStream(
        ffmpeg: String,
        source: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo,
        tempRoot: URL,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        let hlsDirectory = tempRoot.appendingPathComponent("hls", isDirectory: true)
        let playlist = hlsDirectory.appendingPathComponent("playlist.m3u8")
        let segmentPattern = hlsDirectory.appendingPathComponent("segment%05d.ts").path

        do {
            try FileManager.default.createDirectory(at: hlsDirectory, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        onStatus(subtitle == nil ? "STARTING FFMPEG STREAM..." : "FFMPEG STREAM + SUBS")

        let arguments = hlsArguments(
            source: source,
            playlist: playlist.path,
            segmentPattern: segmentPattern,
            subtitle: subtitle,
            mediaInfo: mediaInfo
        )

        self.hlsDirectory = hlsDirectory

        guard await startBackgroundProcess(ffmpeg: ffmpeg, arguments: arguments, onStatus: onStatus) else {
            self.hlsDirectory = nil
            try? FileManager.default.removeItem(at: hlsDirectory)
            return nil
        }

        let ready = await waitForHLSReady(
            source: source,
            playlist: playlist,
            directory: hlsDirectory,
            mediaInfo: mediaInfo,
            onStatus: onStatus
        )

        guard ready else {
            await stop()
            try? FileManager.default.removeItem(at: tempRoot)
            return nil
        }

        return await preparedResult(
            directory: hlsDirectory,
            playlist: playlist,
            cleanupURL: tempRoot,
            mediaInfo: mediaInfo,
            modeLabel: subtitle == nil ? "FFMPEG HLS" : "FFMPEG STREAM + SUBS",
            isLiveTranscode: true,
            onStatus: onStatus
        )
    }

    private func runTranscodeToFile(
        ffmpeg: String,
        source: URL,
        destination: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        let label = subtitle == nil ? "FFMPEG TRANSCODE TO MP4..." : "FFMPEG TRANSCODE + SUBS"
        onStatus(label)

        let arguments = transcodeArguments(
            source: source,
            destination: destination,
            subtitle: subtitle,
            mediaInfo: mediaInfo
        )
        let result = await launchAndWait(ffmpeg: ffmpeg, arguments: arguments, onStatus: onStatus)

        guard result.success, FileManager.default.fileExists(atPath: destination.path) else {
            lastErrorSummary = summarizeFFmpegError(result.errorText) ?? lastErrorSummary
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            return nil
        }

        guard await isPlayable(url: destination) else {
            lastErrorSummary = "TRANSCODE OUTPUT NOT PLAYABLE"
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            return nil
        }

        return await preparedResult(
            fileURL: destination,
            cleanupURL: destination.deletingLastPathComponent(),
            mediaInfo: mediaInfo,
            modeLabel: subtitle == nil ? "FFMPEG TRANSCODE" : "FFMPEG TRANSCODE + SUBS",
            isLiveTranscode: false,
            onStatus: onStatus
        )
    }

    // MARK: - FFmpeg Arguments

    private func remuxArguments(source: URL, destination: URL, subtitle: URL?, mediaInfo: FFmpegMediaInfo) -> [String] {
        var args = baseInputArguments(source: source, subtitle: subtitle)
        args += ["-map", "0:v:0?", "-map", "0:a:0?"]
        appendSubtitleMaps(to: &args, subtitle: subtitle)

        // Video is always copied on this path (that is the whole point — no re-encode).
        // Audio is copied when it is already MP4-compatible, otherwise transcoded to AAC
        // (AVPlayer cannot decode Opus/Vorbis, even inside an MP4 container).
        args += ["-c:v", "copy"]
        if mediaInfo.audioNeedsTranscode {
            args += ["-c:a", "aac", "-b:a", "192k"]
        } else {
            args += ["-c:a", "copy"]
        }
        if subtitle != nil {
            args += ["-c:s", "mov_text"]
        }
        args += ["-movflags", "+faststart", destination.path]
        return args
    }

    private func streamingTranscodeArguments(
        source: URL,
        destination: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo
    ) -> [String] {
        buildTranscodeArguments(
            source: source,
            destination: destination.path,
            subtitle: subtitle,
            mediaInfo: mediaInfo,
            movflags: "frag_keyframe+empty_moov+default_base_moof",
            embedSubtitle: false
        )
    }

    private func transcodeArguments(
        source: URL,
        destination: URL,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo
    ) -> [String] {
        buildTranscodeArguments(
            source: source,
            destination: destination.path,
            subtitle: subtitle,
            mediaInfo: mediaInfo,
            movflags: "+faststart"
        )
    }

    private func hlsArguments(
        source: URL,
        playlist: String,
        segmentPattern: String,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo
    ) -> [String] {
        var args = buildTranscodeArguments(
            source: source,
            destination: playlist,
            subtitle: subtitle,
            mediaInfo: mediaInfo,
            movflags: "",
            embedSubtitle: false
        )
        args += [
            "-f", "hls",
            "-hls_time", "\(targetHLSSegmentDuration)",
            // Keep every segment in the playlist (no sliding window) so AVPlayer
            // doesn't jump when the media sequence advances.
            "-hls_list_size", "0",
            "-hls_flags", "independent_segments+append_list+omit_endlist+temp_file",
            "-hls_segment_filename", segmentPattern,
        ]
        return args
    }

    private func buildTranscodeArguments(
        source: URL,
        destination: String,
        subtitle: URL?,
        mediaInfo: FFmpegMediaInfo,
        movflags: String,
        embedSubtitle: Bool = true
    ) -> [String] {
        let muxSubtitle = embedSubtitle ? subtitle : nil
        var args = baseInputArguments(source: source, subtitle: muxSubtitle)
        args += ["-map", "0:v:0?", "-map", "0:a:0?"]
        if embedSubtitle {
            appendSubtitleMaps(to: &args, subtitle: subtitle)
        }
        args += videoEncoderArguments(for: mediaInfo)
        args += ["-c:a", "aac", "-b:a", "128k"]
        if !movflags.isEmpty {
            args += ["-movflags", movflags]
        }
        args.append(destination)
        return args
    }

    private func baseInputArguments(source: URL, subtitle: URL?) -> [String] {
        var args = ["-hide_banner", "-nostdin", "-y"]
        if NetworkVolume.isNetworkURL(source) {
            args += ["-probesize", "5000000", "-analyzeduration", "5000000"]
        }
        args += ["-i", source.path]
        if let subtitle {
            args += ["-i", subtitle.path]
        }
        return args
    }

    private func appendSubtitleMaps(to args: inout [String], subtitle: URL?) {
        if subtitle != nil {
            args += ["-map", "1:0", "-c:s", "mov_text"]
        } else {
            args += ["-map", "0:s:0?", "-c:s", "mov_text"]
        }
    }

    private func videoEncoderArguments(for mediaInfo: FFmpegMediaInfo) -> [String] {
        let bitrate = targetBitrate(for: mediaInfo)
        if FFmpegLocator.supportsHardwareH264 {
            return ["-c:v", "h264_videotoolbox", "-b:v", bitrate, "-pix_fmt", "yuv420p"]
        }
        return ["-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-b:v", bitrate]
    }

    private func targetBitrate(for mediaInfo: FFmpegMediaInfo) -> String {
        let width = mediaInfo.width ?? 1280
        let height = mediaInfo.height ?? 720
        let pixels = max(width * height, 640 * 360)
        let bitrate = min(max(pixels / 2, 800_000), 8_000_000)
        return "\(bitrate)"
    }

    // MARK: - Process Management

    private struct FFmpegProcessResult {
        let success: Bool
        let errorText: String?
    }

    private func launchAndWait(
        ffmpeg: String,
        arguments: [String],
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = arguments

        let stderr = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return FFmpegProcessResult(success: false, errorText: error.localizedDescription)
        }

        self.process = process
        processStartedAt = Date()
        drainPipe(stderr, onStatus: onStatus)

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { process in
                let data = stderr.fileHandleForReading.readDataToEndOfFile()
                let text = String(data: data, encoding: .utf8)
                let success = process.terminationStatus == 0
                if !success, let text {
                    Task { await self.recordError(text) }
                }
                continuation.resume(returning: FFmpegProcessResult(success: success, errorText: text))
            }
        }
    }

    private func startBackgroundProcess(
        ffmpeg: String,
        arguments: [String],
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = arguments

        let stderr = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            lastErrorSummary = error.localizedDescription
            return false
        }

        self.process = process
        processStartedAt = Date()
        drainPipe(stderr, onStatus: onStatus)
        return true
    }

    private func drainPipe(_ pipe: Pipe, onStatus: @escaping @Sendable (String) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            guard let self else { return }
            Task {
                await self.recordError(text)
                if let fps = await self.parseEstimatedFPS(from: text) {
                    await self.recordEstimatedFPS(fps)
                }
                if let message = await self.progressMessage(from: text) {
                    onStatus(message)
                }
            }
        }
    }

    private func recordEstimatedFPS(_ fps: Double) {
        guard fps.isFinite, fps > 0 else { return }
        lastEstimatedFPS = fps
    }

    private func parseEstimatedFPS(from text: String) -> Double? {
        guard let range = text.range(of: "fps=", options: .backwards) else { return nil }
        let tail = String(text[range.upperBound...])
        let token = String(tail.prefix { $0 != " " && $0 != "\n" && $0 != "\r" })
        return Double(token)
    }

    /// Parses the most recent `time=HH:MM:SS.ss` token from ffmpeg's stderr and turns it
    /// into a human-readable progress string measured against the known duration.
    private func progressMessage(from text: String) -> String? {
        guard let range = text.range(of: "time=", options: .backwards) else { return nil }
        let tail = String(text[range.upperBound...])
        let token = String(tail.prefix { $0 != " " && $0 != "\n" && $0 != "\r" })
        let parts = token.split(separator: ":").map(String.init)
        guard parts.count == 3,
              let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2]) else {
            return nil
        }
        let elapsed = hours * 3600 + minutes * 60 + seconds
        guard elapsed >= 0 else { return nil }

        if let duration = expectedDuration, duration > 0 {
            let percent = min(99, max(0, Int((elapsed / duration) * 100)))
            return "TRANSCODING \(percent)%  (\(Self.clock(elapsed)) / \(Self.clock(duration)))"
        }
        return "TRANSCODING \(Self.clock(elapsed))..."
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func recordError(_ text: String) {
        if let summary = summarizeFFmpegError(text) {
            lastErrorSummary = summary
        }
    }

    private func summarizeFFmpegError(_ text: String?) -> String? {
        guard let text else { return nil }
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for line in lines.reversed() {
            let lower = line.lowercased()
            if lower.contains("error") || lower.contains("invalid") || lower.contains("failed") {
                return line.uppercased()
            }
        }

        return lines.last?.uppercased()
    }

    // MARK: - Readiness

    private func waitForStreamableMP4(
        destination: URL,
        source: URL,
        mediaInfo: FFmpegMediaInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Bool {
        let maxAttempts = streamReadyAttempts(for: source, mediaInfo: mediaInfo)

        for attempt in 0..<maxAttempts {
            if Task.isCancelled { return false }
            if process?.isRunning == false {
                return await hasEnoughStreamableContent(at: destination, mediaInfo: mediaInfo)
            }
            if await hasEnoughStreamableContent(at: destination, mediaInfo: mediaInfo) {
                return true
            }
            if attempt % 4 == 0 {
                onStatus("BUFFERING STREAM...")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        return await hasEnoughStreamableContent(at: destination, mediaInfo: mediaInfo)
    }

    private func hasEnoughStreamableContent(at url: URL, mediaInfo: FFmpegMediaInfo?) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else { return false }

        if let encoded = await FFmpegProbe.encodedDuration(of: url),
           encoded >= minStreamableDuration {
            return true
        }

        if let expected = mediaInfo?.duration ?? expectedDuration,
           let encoded = await FFmpegProbe.encodedDuration(of: url),
           encoded > 0,
           encoded >= expected * 0.02 {
            return true
        }

        return false
    }

    private func waitForHLSReady(
        source: URL,
        playlist: URL,
        directory: URL,
        mediaInfo: FFmpegMediaInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> Bool {
        let maxAttempts = hlsReadyAttempts(for: source, mediaInfo: mediaInfo)

        for attempt in 0..<maxAttempts {
            if Task.isCancelled { return false }

            let playlistReady = FileManager.default.fileExists(atPath: playlist.path)
            let segments = await segmentCount(in: directory)

            if playlistReady, segments >= minHLSSegmentsBeforePlayback {
                if let data = try? Data(contentsOf: playlist),
                   let text = String(data: data, encoding: .utf8),
                   text.contains("#EXTINF") {
                    return true
                }
            }

            if process?.isRunning == false, playlistReady, segments > 0 {
                return true
            }

            if attempt % 4 == 0 {
                onStatus("BUFFERING STREAM...")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        return false
    }

    private func segmentCount(in directory: URL) async -> Int {
        await Task.detached {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            return contents.filter { $0.hasSuffix(".ts") }.count
        }.value
    }

    private func streamReadyAttempts(for source: URL, mediaInfo: FFmpegMediaInfo?) -> Int {
        let duration = mediaInfo?.duration ?? expectedDuration ?? 120
        return min(120, max(20, Int(duration * 2)))
    }

    private func hlsReadyAttempts(for source: URL, mediaInfo: FFmpegMediaInfo?) -> Int {
        streamReadyAttempts(for: source, mediaInfo: mediaInfo)
    }

    private func isPlayable(url: URL) async -> Bool {
        await FFmpegProbe.isPlayable(url: url)
    }

    // MARK: - Serving

    private func preparedResult(
        fileURL: URL,
        cleanupURL: URL,
        mediaInfo: FFmpegMediaInfo,
        modeLabel: String,
        isLiveTranscode: Bool,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        outputURL = cleanupURL

        // Finished files play straight from disk. A growing fragmented MP4 must be
        // served over HTTP with Range requests — AVPlayer treats a file:// URL as fixed
        // size and stops once the initial ~few seconds are consumed.
        if isLiveTranscode {
            let server = LocalMediaServer()
            mediaServer = server

            do {
                let playbackURL = try await server.start(servingFile: fileURL)
                onStatus(modeLabel)
                return FFmpegPlaybackPreparation(
                    playbackURL: playbackURL,
                    cleanupURL: cleanupURL,
                    duration: mediaInfo.duration,
                    modeLabel: modeLabel,
                    isLiveTranscode: true
                )
            } catch {
                lastErrorSummary = error.localizedDescription
                await server.stop()
                mediaServer = nil
                return nil
            }
        }

        let duration = await FFmpegProbe.encodedDuration(of: fileURL) ?? mediaInfo.duration
        onStatus(modeLabel)
        return FFmpegPlaybackPreparation(
            playbackURL: fileURL,
            cleanupURL: cleanupURL,
            duration: duration,
            modeLabel: modeLabel,
            isLiveTranscode: false
        )
    }

    private func preparedResult(
        directory: URL,
        playlist: URL,
        cleanupURL: URL,
        mediaInfo: FFmpegMediaInfo,
        modeLabel: String,
        isLiveTranscode: Bool,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> FFmpegPlaybackPreparation? {
        outputURL = cleanupURL

        let server = LocalMediaServer()
        mediaServer = server

        do {
            let playbackURL = try await server.start(serving: directory)
            onStatus(modeLabel)
            return FFmpegPlaybackPreparation(
                playbackURL: playbackURL,
                cleanupURL: cleanupURL,
                duration: mediaInfo.duration,
                modeLabel: modeLabel,
                isLiveTranscode: isLiveTranscode
            )
        } catch {
            lastErrorSummary = error.localizedDescription
            await server.stop()
            mediaServer = nil
            return nil
        }
    }
}