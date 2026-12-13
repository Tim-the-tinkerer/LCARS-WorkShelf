import AppKit
import AVFoundation
import Foundation
import WebKit

enum AudioPlaybackState: Equatable {
    case loading
    case stopped
    case paused
    case playing
    case failed
}

extension AudioPlaybackState {
    var telemetryLabel: String {
        switch self {
        case .loading: "LOADING"
        case .stopped: "STOPPED"
        case .paused: "PAUSED"
        case .playing: "PLAYING"
        case .failed: "FAILED"
        }
    }
}

@MainActor
final class AudioPreviewPlayer: ObservableObject {
    @Published private(set) var state: AudioPlaybackState = .stopped
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isLoaded = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkStatus: String = ""
    @Published private(set) var loadingMessage: String?
    @Published private(set) var usesAVPlayerVideo = false
    @Published private(set) var usesWebKitVideo = false
    @Published private(set) var subtitleTracks: [SubtitleTrack] = []
    @Published private(set) var selectedSubtitleTrackIndex = 0
    @Published var subtitlesEnabled = true
    @Published private(set) var currentSubtitleText: String?

    var isPlaying: Bool { state == .playing }
    var hasSubtitles: Bool { !subtitleTracks.isEmpty }

    var selectedSubtitleLabel: String? {
        guard subtitleTracks.indices.contains(selectedSubtitleTrackIndex) else { return nil }
        return subtitleTracks[selectedSubtitleTrackIndex].label
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    var usesInAppTransport: Bool {
        state != .loading && state != .failed
    }

    private enum Backend {
        case avPlayer(AVPlayer, AVPlayerItem)
        case audioPlayer(AVAudioPlayer)
        case webKit(WebKitVideoPlayerController)
    }

    private var backend: Backend?
    private var mediaServer: LocalMediaServer?
    private var ffmpegPipeline: FFmpegVideoPipeline?
    private var tempPlaybackURL: URL?
    private var pendingWebKitURL: URL?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var timeControlObservation: NSKeyValueObservation?
    private var progressTimer: Timer?
    private var webKitProgressTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var activeMediaURL: URL?
    /// Exact URL handed to the playback backend after network staging / path resolution.
    private var activePlaybackURL: URL?
    private var loadGeneration = 0
    private var subtitleCues: [SubtitleCue] = []
    private var extractedSubtitleURL: URL?
    private var lastPlaybackError: String?
    private var usesLiveTranscodePlayback = false
    private var playbackEndedNotified = false

    var onPlaybackEnded: (() -> Void)?

    var avPlayer: AVPlayer? {
        guard case .avPlayer(let player, _) = backend else { return nil }
        return player
    }

    var webKitController: WebKitVideoPlayerController? {
        guard case .webKit(let controller) = backend else { return nil }
        return controller
    }

    func load(url: URL) {
        loadMedia(url: url, video: false)
    }

    func loadVideo(url: URL) {
        loadMedia(url: url, video: true)
    }

    // MARK: - Load lifecycle

    private func loadMedia(url: URL, video: Bool) {
        prepareForMediaLoad(url: url, video: video)
        let generation = loadGeneration

        loadTask = Task {
            let playbackURL = await resolvePlaybackURL(for: url, generation: generation)
            guard isCurrentLoad(url: url, generation: generation) else { return }
            // Remember the resolved path so staging cache identity is not the only check.
            activePlaybackURL = playbackURL.standardizedFileURL

            if video {
                await prepareSubtitles(for: url, generation: generation)
                guard isCurrentLoad(url: url, generation: generation) else { return }
                await loadVideoWithFallbacks(url: playbackURL, generation: generation)
            } else {
                startArtworkLoad(for: artworkSourceURL() ?? playbackURL, generation: generation)
                await loadAudioWithFallbacks(url: playbackURL, generation: generation)
            }
        }
    }

    private func prepareForMediaLoad(url: URL, video: Bool) {
        loadTask?.cancel()
        loadTask = nil
        pendingWebKitURL = nil
        removeObservers()
        stopProgressTimer()

        let pipeline = ffmpegPipeline
        ffmpegPipeline = nil
        if let pipeline { Task { await pipeline.stop() } }

        let oldServer = mediaServer
        mediaServer = nil
        if let oldServer { Task { await oldServer.stop() } }

        teardownBackend()
        cleanupTempPlaybackURL()

        loadGeneration += 1
        playbackEndedNotified = false
        activeMediaURL = url
        activePlaybackURL = nil
        lastPlaybackError = nil
        usesLiveTranscodePlayback = false

        errorMessage = nil
        state = .loading
        isLoaded = true
        loadingMessage = nil
        currentTime = 0
        duration = 0
        clearSubtitles()

        if video {
            artworkTask?.cancel()
            artworkTask = nil
            artwork = nil
        } else {
            artworkTask?.cancel()
            artwork = nil
            artworkStatus = ""
        }
    }

    /// Prefer the locally staged copy for artwork/metadata when network staging succeeded.
    private func artworkSourceURL() -> URL? {
        if let playback = activePlaybackURL { return playback }
        guard let mediaURL = activeMediaURL else { return nil }
        return NetworkMediaCache.localCachedURLIfPresent(for: mediaURL) ?? mediaURL
    }

    private func resolvePlaybackURL(for url: URL, generation: Int) async -> URL {
        // Always let the off-main `localURL` path decide. A main-thread `shouldStage`
        // preflight would hit SMB metadata on a sick Wi-Fi link before staging starts.
        if let local = await NetworkMediaCache.localURL(for: url, onStatus: { [weak self] status in
            Task { @MainActor in
                guard let self, self.isCurrentLoad(url: url, generation: generation) else { return }
                self.loadingMessage = status
            }
        }) {
            return local
        }
        // Staging failed or was cancelled — fall back to the network path when still current.
        guard isCurrentLoad(url: url, generation: generation) else { return url }
        return url
    }

    /// Cancel an in-flight network stage / media load from the preview UI.
    func cancelStaging() {
        guard state == .loading else { return }
        loadTask?.cancel()
        loadTask = nil
        loadingMessage = "STAGING CANCELLED"
        state = .stopped
        isLoaded = false
        activePlaybackURL = nil
    }

    var isStagingFromNetwork: Bool {
        state == .loading && (loadingMessage?.contains("STAGING") == true)
    }

    private func isCurrentLoad(url: URL, generation: Int) -> Bool {
        guard !Task.isCancelled,
              generation == loadGeneration,
              let active = activeMediaURL else {
            return false
        }

        let activePath = active.standardizedFileURL
        let urlPath = url.standardizedFileURL
        if activePath == urlPath { return true }

        // Exact resolved playback URL (staged cache, remux output, etc.).
        if let playback = activePlaybackURL?.standardizedFileURL, playback == urlPath {
            return true
        }

        // Network staging copies media to a local cache URL for playback; treat that
        // staged copy as the same load as the original network path. Local existence
        // only — do not revalidate against the network volume on the main actor.
        if let cached = NetworkMediaCache.localCachedURLIfPresent(for: activePath),
           cached.standardizedFileURL == urlPath {
            return true
        }

        return false
    }

    private func markPlaybackReady(message: String? = nil) {
        loadingMessage = message
        errorMessage = nil
    }

    // MARK: - Artwork

    private func startArtworkLoad(for artworkURL: URL, generation: Int) {
        artworkTask?.cancel()
        artwork = nil
        artworkStatus = "SEARCHING FOR ARTWORK…"
        artworkTask = Task { @MainActor in
            let image = await AudioArtworkLoader.loadArtwork(from: artworkURL)
            guard let mediaURL = activeMediaURL,
                  isCurrentLoad(url: mediaURL, generation: generation) else { return }
            artwork = image
            artworkStatus = image == nil ? "NO EMBEDDED ARTWORK FOUND" : ""
        }
    }

    private func ensureArtworkIfNeeded(for artworkURL: URL, generation: Int) async {
        guard artwork == nil,
              let mediaURL = activeMediaURL,
              isCurrentLoad(url: mediaURL, generation: generation) else { return }
        guard let image = await AudioArtworkLoader.loadArtwork(from: artworkURL) else { return }
        guard isCurrentLoad(url: mediaURL, generation: generation) else { return }
        artwork = image
        artworkStatus = ""
    }

    private func teardownBackend() {
        switch backend {
        case .avPlayer(let player, _):
            player.pause()
        case .audioPlayer(let player):
            player.stop()
        case .webKit(let controller):
            controller.cleanup()
        case .none:
            break
        }
        backend = nil
        usesAVPlayerVideo = false
        usesWebKitVideo = false
    }

    // MARK: - Transport

    func play() {
        guard errorMessage == nil else { return }
        switch backend {
        case .avPlayer(let player, _):
            player.play()
            state = .playing
        case .audioPlayer(let player):
            player.play()
            startProgressTimer()
            state = .playing
        case .webKit(let controller):
            controller.play()
            startWebKitProgressTimer()
            state = .playing
        case .none:
            break
        }
    }

    func pause() {
        switch backend {
        case .avPlayer(let player, _):
            player.pause()
        case .audioPlayer(let player):
            player.pause()
            stopProgressTimer()
        case .webKit(let controller):
            controller.pause()
            stopWebKitProgressTimer()
        case .none:
            break
        }
        if state == .playing { state = .paused }
    }

    func stopPlayback() {
        switch backend {
        case .avPlayer(let player, _):
            player.pause()
            player.seek(to: .zero)
        case .audioPlayer(let player):
            player.stop()
            player.currentTime = 0
            stopProgressTimer()
        case .webKit(let controller):
            controller.stop()
            stopWebKitProgressTimer()
        case .none:
            break
        }
        currentTime = 0
        if state != .failed, state != .loading { state = .stopped }
    }

    func togglePlayback() {
        if isPlaying { pause() } else { play() }
    }

    func replay() {
        playbackEndedNotified = false
        seek(to: 0)
        play()
    }

    func seek(to time: TimeInterval) {
        let clamped = min(max(time, 0), max(duration, 0))
        switch backend {
        case .avPlayer(let player, _):
            player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        case .audioPlayer(let player):
            player.currentTime = clamped
        case .webKit(let controller):
            controller.seek(to: clamped)
        case .none:
            break
        }
        currentTime = clamped
        updateSubtitleText()
        if state == .stopped, clamped > 0 { state = .paused }
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        pendingWebKitURL = nil
        artworkTask?.cancel()
        artworkTask = nil
        removeObservers()
        stopProgressTimer()

        let pipeline = ffmpegPipeline
        ffmpegPipeline = nil
        if let pipeline { Task { await pipeline.stop() } }

        let oldServer = mediaServer
        mediaServer = nil
        if let oldServer { Task { await oldServer.stop() } }

        teardownBackend()
        cleanupTempPlaybackURL()

        loadGeneration += 1
        activeMediaURL = nil
        usesLiveTranscodePlayback = false
        state = .stopped
        currentTime = 0
        duration = 0
        isLoaded = false
        errorMessage = nil
        artwork = nil
        loadingMessage = nil
        clearSubtitles()
    }

    func toggleSubtitles() {
        guard hasSubtitles else { return }
        subtitlesEnabled.toggle()
        updateSubtitleText()
    }

    func cycleSubtitleTrack() {
        guard subtitleTracks.count > 1 else {
            toggleSubtitles()
            return
        }
        selectedSubtitleTrackIndex = (selectedSubtitleTrackIndex + 1) % subtitleTracks.count
        let generation = loadGeneration
        let url = activeMediaURL
        Task { await loadSelectedSubtitleCues(generation: generation, mediaURL: url) }
    }

    var statusLabel: String {
        switch state {
        case .loading: return "LOADING"
        case .playing: return "PLAYING"
        case .paused: return "PAUSED"
        case .stopped: return "STOPPED"
        case .failed: return "FAILED"
        }
    }

    // MARK: - Subtitles

    private func prepareSubtitles(for videoURL: URL, generation: Int) async {
        clearSubtitles()
        let discovered = await Task.detached { SubtitleLoader.discover(for: videoURL) }.value
        guard isCurrentLoad(url: videoURL, generation: generation) else { return }

        var tracks = discovered
        if tracks.isEmpty,
           !NetworkVolume.isNetworkURL(videoURL),
           let embedded = await SubtitleLoader.extractEmbeddedSubtitle(from: videoURL) {
            guard isCurrentLoad(url: videoURL, generation: generation) else { return }
            extractedSubtitleURL = embedded.url
            tracks = [embedded]
        }
        guard isCurrentLoad(url: videoURL, generation: generation) else { return }

        subtitleTracks = tracks
        subtitlesEnabled = !tracks.isEmpty
        selectedSubtitleTrackIndex = SubtitleLoader.defaultTrackIndex(in: tracks)
        await loadSelectedSubtitleCues(generation: generation, mediaURL: videoURL)
    }

    private func loadSelectedSubtitleCues(generation: Int, mediaURL: URL?) async {
        guard let mediaURL, generation == loadGeneration else { return }
        guard subtitleTracks.indices.contains(selectedSubtitleTrackIndex) else {
            subtitleCues = []
            currentSubtitleText = nil
            return
        }
        let track = subtitleTracks[selectedSubtitleTrackIndex]
        subtitleCues = await SubtitleLoader.loadCues(from: track.url)
        guard generation == loadGeneration, activeMediaURL == mediaURL else { return }
        updateSubtitleText()
    }

    private func updateSubtitleText() {
        guard subtitlesEnabled else {
            currentSubtitleText = nil
            return
        }
        currentSubtitleText = SubtitleLoader.cue(at: currentTime, in: subtitleCues)
    }

    private func clearSubtitles() {
        subtitleTracks = []
        subtitleCues = []
        selectedSubtitleTrackIndex = 0
        subtitlesEnabled = true
        currentSubtitleText = nil
        if let extractedSubtitleURL {
            try? FileManager.default.removeItem(at: extractedSubtitleURL)
        }
        extractedSubtitleURL = nil
    }

    private var selectedSubtitleURL: URL? {
        guard subtitlesEnabled,
              subtitleTracks.indices.contains(selectedSubtitleTrackIndex) else { return nil }
        return subtitleTracks[selectedSubtitleTrackIndex].url
    }

    // MARK: - Audio loading

    private func loadAudioWithFallbacks(url: URL, generation: Int) async {
        loadingMessage = "LOADING AUDIO..."
        lastPlaybackError = nil

        let webKitFirst = PreviewLoader.prefersWebKitAudioPlayback(url)

        if webKitFirst {
            if await tryInlineWebKitPlayback(fileURL: url, audioOnly: true, generation: generation) { return }
            if await tryAVPlayer(url: url, forVideo: false, generation: generation) { return }
            if !NetworkVolume.isNetworkURL(url),
               await tryAVAudioPlayer(url: url, generation: generation, reason: "") { return }
        } else {
            if await tryAVPlayer(url: url, forVideo: false, generation: generation) { return }
            if !NetworkVolume.isNetworkURL(url),
               await tryAVAudioPlayer(url: url, generation: generation, reason: "") { return }
            if await tryInlineWebKitPlayback(fileURL: url, audioOnly: true, generation: generation) { return }
        }

        if let lastPlaybackError {
            setFailure(lastPlaybackError, generation: generation, url: url)
        } else {
            setFailure("AUDIO PLAYBACK FAILED — USE OPEN WITH", generation: generation, url: url)
        }
    }

    private func tryAVAudioPlayer(url: URL, generation: Int, reason: String) async -> Bool {
        guard isCurrentLoad(url: url, generation: generation) else { return false }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            guard player.duration > 0 else {
                lastPlaybackError = failureMessage(from: reason, fallback: "INVALID AUDIO DURATION")
                return false
            }
            guard isCurrentLoad(url: url, generation: generation) else { return false }

            backend = .audioPlayer(player)
            duration = player.duration
            currentTime = 0
            markPlaybackReady()
            play()
            await ensureArtworkIfNeeded(for: url, generation: generation)
            return true
        } catch {
            lastPlaybackError = failureMessage(from: reason, fallback: error.localizedDescription)
            return false
        }
    }

    // MARK: - Video loading

    private func loadVideoWithFallbacks(url: URL, generation: Int) async {
        loadingMessage = "LOADING VIDEO..."
        lastPlaybackError = nil

        let webKitFirst = await prefersWebKitVideoPlayback(for: url)
        let ffmpegAvailable = FFmpegLocator.isAvailable
        let nativelyPlayable = PreviewLoader.isNativelyPlayableVideo(url)

        if webKitFirst {
            // webm/ogv (VP8/VP9/AV1/Opus): WKWebView decodes these natively on macOS with
            // NO transcoding, and renders a sidecar WebVTT via <track>. This is the fast
            // path and how WebM is meant to play. FFmpeg is only a fallback.
            let webKitSubtitle = subtitlesEnabled ? selectedSubtitleURL : nil
            if await tryInlineWebKitPlayback(fileURL: url, audioOnly: false, generation: generation, subtitleFileURL: webKitSubtitle) { return }
            if ffmpegAvailable {
                if await tryFFmpegPlayback(url: url, generation: generation) { return }
            }
            if await tryAVPlayer(url: url, forVideo: true, generation: generation) { return }
        } else if nativelyPlayable {
            // mp4/mov/m4v/qt — AVPlayer handles these directly and fastest.
            if await tryAVPlayer(url: url, forVideo: true, generation: generation) { return }
            if ffmpegAvailable {
                if await tryFFmpegPlayback(url: url, generation: generation) { return }
            }
            if await tryInlineWebKitPlayback(fileURL: url, audioOnly: false, generation: generation) { return }
        } else {
            // mkv/avi/flv/wmv/ts/… — AVFoundation usually cannot open the container at all,
            // so a leading AVPlayer attempt just stalls ~12s. Go straight to FFmpeg.
            if ffmpegAvailable {
                if await tryFFmpegPlayback(url: url, generation: generation) { return }
            }
            if await tryAVPlayer(url: url, forVideo: true, generation: generation) { return }
            if await tryInlineWebKitPlayback(fileURL: url, audioOnly: false, generation: generation) { return }
        }

        if let lastPlaybackError {
            setFailure(lastPlaybackError, generation: generation, url: url)
        } else if FFmpegLocator.isAvailable {
            setFailure("VIDEO PLAYBACK FAILED — USE OPEN WITH", generation: generation, url: url)
        } else {
            setFailure("INSTALL FFMPEG FOR MORE FORMATS: BREW INSTALL FFMPEG", generation: generation, url: url)
        }
    }

    func pipelineTelemetrySnapshot() async -> FFmpegPipelineTelemetry? {
        guard let pipeline = ffmpegPipeline else { return nil }
        return await pipeline.telemetrySnapshot()
    }

    func playbackTelemetrySnapshot(
        isVideo: Bool,
        isFFmpegEncoding: Bool,
        hlsActive: Bool
    ) -> PlayerPlaybackSnapshot {
        let sourceURL = activeMediaURL
        let stagedCacheURL = sourceURL.flatMap { NetworkMediaCache.localCachedURLIfPresent(for: $0) }
        let backends = resolvePlaybackBackends(
            isFFmpegEncoding: isFFmpegEncoding,
            hlsActive: hlsActive
        )
        let modeLabel = PreviewMediaTelemetryBuilder.normalizedModeLabel(from: loadingMessage)
        let parsedProgress = PreviewMediaTelemetryBuilder.parseTranscodePercent(from: loadingMessage)
        let transcodeProgress: Double? = if let parsedProgress {
            parsedProgress
        } else if isFFmpegEncoding || usesLiveTranscodePlayback {
            progress > 0 ? progress : nil
        } else {
            nil
        }

        return PlayerPlaybackSnapshot(
            sourceURL: sourceURL,
            stagedCacheURL: stagedCacheURL,
            isVideo: isVideo,
            playbackBackend: backends.primary,
            auxiliaryBackend: backends.auxiliary,
            modeLabel: modeLabel,
            playbackState: state.telemetryLabel,
            progress: progress,
            transcodeProgress: transcodeProgress,
            transcodeProgressLabel: loadingMessage,
            isTranscoding: isFFmpegEncoding || usesLiveTranscodePlayback
        )
    }

    private func resolvePlaybackBackends(
        isFFmpegEncoding: Bool,
        hlsActive: Bool
    ) -> (primary: String, auxiliary: String?) {
        let auxiliary = mediaServer != nil ? "LOCAL MEDIA SERVER" : nil

        switch backend {
        case .webKit:
            return ("WEBKIT", auxiliary)
        case .audioPlayer:
            return ("AVPLAYER", auxiliary)
        case .avPlayer:
            if ffmpegPipeline != nil || isFFmpegEncoding {
                if hlsActive || loadingMessage?.uppercased().contains("HLS") == true {
                    return ("FFMPEG HLS", auxiliary)
                }
                if usesLiveTranscodePlayback || isFFmpegEncoding {
                    return ("FFMPEG TRANSCODE", auxiliary)
                }
                return ("FFMPEG", auxiliary)
            }
            return ("AVPLAYER", auxiliary)
        case nil:
            if state == .loading {
                let message = loadingMessage?.uppercased() ?? ""
                if message.contains("STAGING") { return ("STAGING", nil) }
                if message.contains("FFMPEG") || message.contains("TRANSCOD") {
                    return ("FFMPEG", nil)
                }
                if message.contains("INLINE") || message.contains("WEBKIT") {
                    return ("WEBKIT", nil)
                }
                return ("LOADING", nil)
            }
            return ("IDLE", nil)
        }
    }

    /// WKWebView plays VP8/VP9 WebM inline on macOS. AV1 WebM needs FFmpeg → H.264.
    private func prefersWebKitVideoPlayback(for url: URL) async -> Bool {
        await MediaPipelineDiagnostics.prefersWebKitVideoPlayback(for: url)
    }

    private func tryInlineWebKitPlayback(
        fileURL: URL,
        audioOnly: Bool,
        generation: Int,
        subtitleFileURL: URL? = nil
    ) async -> Bool {
        guard isCurrentLoad(url: fileURL, generation: generation) else { return false }

        await stopMediaServer()

        let server = LocalMediaServer()
        mediaServer = server

        let httpURL: URL
        do {
            httpURL = try await server.start(servingFile: fileURL)
        } catch {
            await stopMediaServer()
            return false
        }

        // WebKit renders WebVTT sidecars natively. The subtitle must live in the same
        // directory as the video (so the local server already serves it) and be a .vtt
        // file (the only format <track> accepts).
        var subtitleHTTPURL: URL?
        if !audioOnly,
           let subtitleFileURL,
           subtitleFileURL.pathExtension.lowercased() == "vtt",
           subtitleFileURL.deletingLastPathComponent().standardizedFileURL.path
             == fileURL.deletingLastPathComponent().standardizedFileURL.path {
            subtitleHTTPURL = LocalMediaServer.httpURL(
                base: httpURL.deletingLastPathComponent(),
                fileName: subtitleFileURL.lastPathComponent
            )
        }

        guard isCurrentLoad(url: fileURL, generation: generation) else {
            await stopMediaServer()
            return false
        }

        loadingMessage = audioOnly ? "STARTING INLINE AUDIO..." : "STARTING INLINE PLAYBACK..."

        if duration <= 0,
           !NetworkVolume.isNetworkURL(fileURL),
           let probeDuration = await FFmpegProbe.encodedDuration(of: fileURL) {
            duration = probeDuration
        }

        if await tryWebKitPlayer(
            url: httpURL,
            audioOnly: audioOnly,
            generation: generation,
            subtitleURL: subtitleHTTPURL,
            loadTimeout: 60
        ) {
            markPlaybackReady(message: audioOnly ? "INLINE AUDIO" : "INLINE PLAYBACK")
            return true
        }

        await stopMediaServer()
        return false
    }

    private func tryFFmpegPlayback(url: URL, generation: Int) async -> Bool {
        guard FFmpegLocator.isAvailable else { return false }
        guard isCurrentLoad(url: url, generation: generation) else { return false }

        await stopFFmpegPipelineIfNeeded()

        let pipeline = FFmpegVideoPipeline()
        ffmpegPipeline = pipeline

        let subtitleURL = subtitlesEnabled ? selectedSubtitleURL : nil
        let result = await pipeline.preparePlayback(
            source: url,
            subtitle: subtitleURL
        ) { [weak self] status in
            Task { @MainActor in
                guard let self, self.isCurrentLoad(url: url, generation: generation) else { return }
                self.loadingMessage = status
            }
        }

        guard isCurrentLoad(url: url, generation: generation) else {
            await stopFFmpegPipelineIfNeeded()
            return false
        }

        switch result {
        case .success(let prepared):
            tempPlaybackURL = prepared.cleanupURL
            if let preparedDuration = prepared.duration, preparedDuration > 0 {
                duration = preparedDuration
            }
            loadingMessage = prepared.modeLabel
            usesLiveTranscodePlayback = prepared.isLiveTranscode

            let isStream = !prepared.playbackURL.isFileURL
            if await tryAVPlayer(
                url: prepared.playbackURL,
                forVideo: true,
                generation: generation,
                isStream: isStream,
                isLiveTranscode: prepared.isLiveTranscode
            ) {
                markPlaybackReady(message: prepared.modeLabel)
                return true
            }

            if !prepared.playbackURL.isFileURL,
               await tryWebKitPlayer(
                   url: prepared.playbackURL,
                   audioOnly: false,
                   generation: generation,
                   loadTimeout: 60
               ) {
                markPlaybackReady(message: prepared.modeLabel)
                return true
            }

            lastPlaybackError = "FFMPEG READY BUT PLAYER FAILED"
            await stopFFmpegPipelineIfNeeded()
            return false

        case .failure(let message):
            lastPlaybackError = message
            await stopFFmpegPipelineIfNeeded()
            return false
        }
    }

    private func tryAVPlayer(
        url: URL,
        forVideo: Bool,
        generation: Int,
        isStream: Bool = false,
        isLiveTranscode: Bool = false
    ) async -> Bool {
        guard isCurrentLoad(url: activeMediaURL ?? url, generation: generation) else { return false }

        removeObservers()
        backend = nil
        usesAVPlayerVideo = false
        usesWebKitVideo = false

        let treatsAsStream = isStream || isLiveTranscode
        let preferPreciseDuration = !treatsAsStream && !NetworkVolume.isNetworkURL(url)
        let asset = AVURLAsset(
            url: url,
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: preferPreciseDuration]
        )

        let playable = NetworkVolume.isNetworkURL(url)
            ? true
            : await FFmpegProbe.isPlayable(url: url)
        guard isCurrentLoad(url: activeMediaURL ?? url, generation: generation), playable else { return false }

        let item = AVPlayerItem(asset: asset)
        if treatsAsStream {
            item.preferredForwardBufferDuration = isLiveTranscode ? 30 : 12
        }
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = treatsAsStream
        if isStream || isLiveTranscode {
            player.currentItem?.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        }
        player.volume = 1
        backend = .avPlayer(player, item)
        usesAVPlayerVideo = forVideo

        if !isLiveTranscode,
           let loadedDuration = try? await asset.load(.duration) {
            let seconds = loadedDuration.seconds
            if seconds.isFinite, seconds > 0 { duration = seconds }
        }

        guard isCurrentLoad(url: activeMediaURL ?? url, generation: generation) else { return false }

        let readyTimeout: TimeInterval
        if treatsAsStream {
            readyTimeout = 25
        } else if NetworkVolume.isNetworkURL(url) {
            readyTimeout = 20
        } else {
            readyTimeout = 12
        }
        _ = await waitForReadyToPlay(item: item, timeout: readyTimeout)
        guard isCurrentLoad(url: activeMediaURL ?? url, generation: generation) else { return false }

        if item.status == .failed {
            removeObservers()
            player.pause()
            backend = nil
            usesAVPlayerVideo = false
            return false
        }

        if forVideo {
            await selectLegibleSubtitleTrack(for: asset, item: item)
        }

        addAVPlayerObservers(for: item, player: player)
        play()

        let progressTimeout = isLiveTranscode ? 50 : (isStream ? 30 : 18)
        if await verifyPlaybackProgress(player: player, item: item, attempts: progressTimeout) {
            guard isCurrentLoad(url: activeMediaURL ?? url, generation: generation) else { return false }
            markPlaybackReady()
            if !forVideo, let artworkURL = artworkSourceURL() {
                await ensureArtworkIfNeeded(for: artworkURL, generation: generation)
            }
            return true
        }

        removeObservers()
        player.pause()
        backend = nil
        usesAVPlayerVideo = false
        return false
    }

    private func tryWebKitPlayer(
        url: URL,
        audioOnly: Bool,
        generation: Int,
        subtitleURL: URL? = nil,
        loadTimeout: TimeInterval = 30
    ) async -> Bool {
        guard isCurrentLoad(url: activeMediaURL ?? URL(fileURLWithPath: "/"), generation: generation) else {
            return false
        }

        removeObservers()
        backend = nil
        usesAVPlayerVideo = false
        usesWebKitVideo = false

        let controller = WebKitVideoPlayerController()
        backend = .webKit(controller)
        usesWebKitVideo = true
        pendingWebKitURL = url
        state = .loading
        errorMessage = nil

        // Let SwiftUI mount the WKWebView host before we wait for layout.
        await Task.yield()

        let viewReady = await waitForWebKitViewReady(controller.webView, timeout: 15)
        guard viewReady, isCurrentLoad(url: activeMediaURL ?? URL(fileURLWithPath: "/"), generation: generation) else {
            controller.cleanup()
            backend = nil
            usesWebKitVideo = false
            pendingWebKitURL = nil
            return false
        }

        guard let pendingWebKitURL,
              await controller.load(mediaURL: pendingWebKitURL, audioOnly: audioOnly, subtitleURL: subtitleURL, timeout: loadTimeout) else {
            controller.cleanup()
            backend = nil
            usesWebKitVideo = false
            self.pendingWebKitURL = nil
            return false
        }

        self.pendingWebKitURL = nil
        guard isCurrentLoad(url: activeMediaURL ?? URL(fileURLWithPath: "/"), generation: generation) else {
            controller.cleanup()
            backend = nil
            usesWebKitVideo = false
            return false
        }

        let loadedDuration = await controller.duration
        if loadedDuration.isFinite, loadedDuration > 0 { duration = loadedDuration }
        currentTime = 0
        controller.play()

        guard await verifyWebKitPlayback(controller: controller, maxSeconds: 20) else {
            controller.cleanup()
            backend = nil
            usesWebKitVideo = false
            return false
        }

        guard isCurrentLoad(url: activeMediaURL ?? URL(fileURLWithPath: "/"), generation: generation) else {
            controller.cleanup()
            backend = nil
            usesWebKitVideo = false
            return false
        }

        startWebKitProgressTimer()
        state = .playing
        errorMessage = nil
        return true
    }

    private func verifyWebKitPlayback(
        controller: WebKitVideoPlayerController,
        maxSeconds: TimeInterval
    ) async -> Bool {
        let attempts = Int(maxSeconds / 0.25)
        for index in 0..<attempts {
            guard !Task.isCancelled else { return false }
            if index % 8 == 0 { controller.play() }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if await controller.hasPlaybackError { return false }
            if await controller.currentTime > 0.1 { return true }
            if await controller.hasDecodedFrames() { return true }
        }
        return false
    }

    private func isWebKitViewReady(_ webView: WKWebView) -> Bool {
        webView.window != nil &&
        webView.superview != nil &&
        webView.bounds.width > 10 &&
        webView.bounds.height > 10
    }

    private func waitForWebKitViewReady(_ webView: WKWebView, timeout: TimeInterval) async -> Bool {
        if isWebKitViewReady(webView) { return true }

        return await withCheckedContinuation { continuation in
            final class Waiter: @unchecked Sendable {
                var finished = false
                var observer: NSObjectProtocol?
            }
            let waiter = Waiter()

            let finish: (Bool) -> Void = { ready in
                guard !waiter.finished else { return }
                waiter.finished = true
                if let observer = waiter.observer {
                    NotificationCenter.default.removeObserver(observer)
                }
                continuation.resume(returning: ready)
            }

            waiter.observer = NotificationCenter.default.addObserver(
                forName: .lcarsWebKitHostAttached,
                object: webView,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    guard self.isWebKitViewReady(webView) else { return }
                    finish(true)
                }
            }

            Task { @MainActor in
                let attempts = Int(timeout / 0.05)
                for _ in 0..<attempts {
                    if self.isWebKitViewReady(webView) {
                        finish(true)
                        return
                    }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                finish(self.isWebKitViewReady(webView))
            }
        }
    }

    private func stopFFmpegPipelineIfNeeded() async {
        guard let pipeline = ffmpegPipeline else { return }
        ffmpegPipeline = nil
        await pipeline.stop()
    }

    private func stopMediaServer() async {
        guard let server = mediaServer else { return }
        mediaServer = nil
        await server.stop()
    }

    private func cleanupTempPlaybackURL() {
        if let tempPlaybackURL {
            try? FileManager.default.removeItem(at: tempPlaybackURL)
        }
        tempPlaybackURL = nil
    }

    private func verifyPlaybackProgress(
        player: AVPlayer,
        item: AVPlayerItem,
        attempts: Int = 15
    ) async -> Bool {
        let startTime = player.currentTime().seconds
        for _ in 0..<attempts {
            guard !Task.isCancelled else { return false }
            try? await Task.sleep(nanoseconds: 200_000_000)
            if player.currentTime().seconds - startTime > 0.05 { return true }
            if item.status == .failed { return false }
        }
        return player.currentTime().seconds - startTime > 0.05
    }

    private func failureMessage(from reason: String, fallback: String) -> String {
        let detail = reason.isEmpty ? fallback : reason
        return "\(detail.uppercased()) — USE OPEN WITH"
    }

    private func setFailure(_ message: String, generation: Int, url: URL) {
        guard isCurrentLoad(url: url, generation: generation) else { return }
        state = .failed
        errorMessage = message
        loadingMessage = nil
        isLoaded = true
    }

    private func waitForReadyToPlay(item: AVPlayerItem, timeout: TimeInterval) async -> Bool {
        if item.status == .readyToPlay { return true }
        if item.status == .failed { return false }

        return await withCheckedContinuation { continuation in
            final class Waiter: @unchecked Sendable {
                var finished = false
                var observation: NSKeyValueObservation?
            }
            let waiter = Waiter()

            let finish: (Bool) -> Void = { value in
                guard !waiter.finished else { return }
                waiter.finished = true
                waiter.observation?.invalidate()
                continuation.resume(returning: value)
            }

            waiter.observation = item.observe(\.status, options: [.new]) { item, _ in
                switch item.status {
                case .readyToPlay: finish(true)
                case .failed: finish(false)
                default: break
                }
            }

            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                finish(item.status == .readyToPlay)
            }
        }
    }

    private func notifyPlaybackEndedIfNeeded() {
        guard !playbackEndedNotified else { return }
        playbackEndedNotified = true
        onPlaybackEnded?()
    }

    // MARK: - Observers

    private func addAVPlayerObservers(for item: AVPlayerItem, player: AVPlayer) {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            Task { @MainActor in
                let seconds = time.seconds
                if self.usesLiveTranscodePlayback {
                    // HLS live transcode can report backward timestamp hops — ignore them.
                    if seconds + 0.35 >= self.currentTime {
                        self.currentTime = seconds
                    }
                } else {
                    self.currentTime = seconds
                }
                self.updateSubtitleText()
                if !self.usesLiveTranscodePlayback {
                    let itemDuration = item.duration.seconds
                    if itemDuration.isFinite, itemDuration > 0,
                       itemDuration > self.duration {
                        self.duration = itemDuration
                    }
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                // Live HLS may signal end-of-item when waiting for the next segment.
                if self.usesLiveTranscodePlayback,
                   let pipeline = self.ffmpegPipeline,
                   await pipeline.isEncoding {
                    return
                }
                self.state = .stopped
                self.currentTime = self.duration
                self.notifyPlaybackEndedIfNeeded()
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state != .loading, self.state != .failed else { return }
                switch player.timeControlStatus {
                case .playing:
                    if self.state != .playing { self.state = .playing }
                case .paused:
                    if self.state == .playing { self.state = .paused }
                default: break
                }
            }
        }
    }

    private func removeObservers() {
        timeControlObservation = nil
        if let timeObserver, case .avPlayer(let player, _) = backend {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
    }

    private func startProgressTimer() {
        stopProgressTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard case .audioPlayer(let player) = self.backend else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying, self.state == .playing {
                    self.state = .stopped
                    self.currentTime = self.duration
                    self.stopProgressTimer()
                    self.notifyPlaybackEndedIfNeeded()
                }
            }
        }
    }

    private func startWebKitProgressTimer() {
        stopWebKitProgressTimer()
        webKitProgressTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard case .webKit(let controller) = self.backend else { return }
                self.currentTime = await controller.currentTime
                self.updateSubtitleText()
                let loadedDuration = await controller.duration
                if loadedDuration.isFinite, loadedDuration > 0 {
                    self.duration = loadedDuration
                }
                let playing = await controller.isPlaying
                if !playing,
                   self.state == .playing,
                   self.currentTime >= max(self.duration - 0.2, 0) {
                    self.state = .stopped
                    self.stopWebKitProgressTimer()
                    self.notifyPlaybackEndedIfNeeded()
                }
            }
        }
    }

    private func stopWebKitProgressTimer() {
        webKitProgressTask?.cancel()
        webKitProgressTask = nil
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
        stopWebKitProgressTimer()
    }

    private func selectLegibleSubtitleTrack(for asset: AVURLAsset, item: AVPlayerItem) async {
        guard subtitlesEnabled, subtitleCues.isEmpty else { return }
        guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }

        let englishOption = group.options.first { option in
            if let tag = option.extendedLanguageTag?.lowercased(),
               SubtitleLoader.isEnglishLanguage(tag) { return true }
            if let code = option.locale?.language.languageCode?.identifier.lowercased(),
               SubtitleLoader.isEnglishLanguage(code) { return true }
            return false
        }

        guard let option = englishOption ?? group.defaultOption ?? group.options.first else { return }
        item.select(option, in: group)
    }

    nonisolated static func formatTime(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let total = Int(time.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}