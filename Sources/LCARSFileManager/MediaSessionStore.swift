import Foundation

/// Media playback session and queue state, isolated from file-browser navigation so
/// track changes and player-driven UI do not invalidate the whole browser graph.
@MainActor
final class MediaSessionStore: ObservableObject {
    let audioPlayer = AudioPreviewPlayer()

    @Published private(set) var previewMinimized = false
    @Published var mediaPlayerDetached = false
    @Published private(set) var detachedPlayerMiniMode = false
    @Published var mediaPlayerDetachToken = 0

    @Published private(set) var previewAudioURL: URL?
    @Published private(set) var previewVideoURL: URL?

    @Published private(set) var mediaQueueEntries: [FileEntry] = []
    @Published private(set) var mediaQueueIndex: Int?
    @Published private(set) var mediaQueuePlaybackOrder: [Int] = []
    @Published private(set) var mediaQueuePlaybackPosition = 0
    @Published private(set) var mediaQueueScope: MediaQueueScope = .folder
    @Published var mediaQueueAutoAdvance = MediaQueueSettingsStore.loadAutoAdvance()
    @Published var mediaQueueShuffleEnabled = MediaQueueSettingsStore.loadShuffleEnabled()
    @Published var mediaQueueRepeatMode = MediaQueueSettingsStore.loadRepeatMode()

    var isMediaPlaybackActive: Bool {
        previewAudioURL != nil || previewVideoURL != nil
    }

    /// Mini player docked in the main window (playback continues while browsing).
    var isPinnedMediaActive: Bool {
        previewMinimized && isMediaPlaybackActive && !mediaPlayerDetached
    }

    var needsDetachedMediaPlaybackHost: Bool {
        mediaPlayerDetached && isMediaPlaybackActive
    }

    var needsDockedMediaPlaybackHost: Bool {
        isPinnedMediaActive
    }

    var isMediaQueueActive: Bool {
        isMediaPlaybackActive && !mediaQueueEntries.isEmpty
    }

    var mediaQueuePositionLabel: String {
        guard !mediaQueueEntries.isEmpty,
              mediaQueuePlaybackOrder.indices.contains(mediaQueuePlaybackPosition) else {
            return ""
        }
        return "\(mediaQueuePlaybackPosition + 1) / \(mediaQueueEntries.count)"
    }

    var mediaQueueScopeLabel: String {
        mediaQueueScope == .selection ? "SELECTION" : "FOLDER"
    }

    func setPlaybackURLs(audio: URL?, video: URL?) {
        previewAudioURL = audio
        previewVideoURL = video
    }

    func setPreviewAudioURL(_ url: URL?) {
        previewAudioURL = url
    }

    func setPreviewVideoURL(_ url: URL?) {
        previewVideoURL = url
    }

    func setQueue(
        entries: [FileEntry],
        index: Int?,
        order: [Int],
        position: Int,
        scope: MediaQueueScope
    ) {
        mediaQueueEntries = entries
        mediaQueueIndex = index
        mediaQueuePlaybackOrder = order
        mediaQueuePlaybackPosition = position
        mediaQueueScope = scope
    }

    func clearQueue() {
        mediaQueueEntries = []
        mediaQueueIndex = nil
        mediaQueuePlaybackOrder = []
        mediaQueuePlaybackPosition = 0
        mediaQueueScope = .folder
    }

    func clearPlaybackPresentation() {
        previewMinimized = false
        mediaPlayerDetached = false
        detachedPlayerMiniMode = false
        previewAudioURL = nil
        previewVideoURL = nil
        clearQueue()
    }

    func setPreviewMinimized(_ value: Bool) {
        previewMinimized = value
    }

    func detachPlayer() {
        mediaPlayerDetached = true
        detachedPlayerMiniMode = false
        previewMinimized = true
        mediaPlayerDetachToken += 1
    }

    func attachPlayer() {
        mediaPlayerDetached = false
        detachedPlayerMiniMode = false
    }

    func setDetachedMiniMode(_ mini: Bool) {
        guard mediaPlayerDetached else { return }
        detachedPlayerMiniMode = mini
    }

    func setQueuePosition(_ position: Int, entryIndex: Int) {
        mediaQueuePlaybackPosition = position
        mediaQueueIndex = entryIndex
    }

    func setAutoAdvance(_ value: Bool) {
        mediaQueueAutoAdvance = value
        MediaQueueSettingsStore.saveAutoAdvance(value)
    }

    func setShuffleEnabled(_ value: Bool) {
        mediaQueueShuffleEnabled = value
        MediaQueueSettingsStore.saveShuffleEnabled(value)
    }

    func setRepeatMode(_ mode: MediaQueueRepeatMode) {
        mediaQueueRepeatMode = mode
        MediaQueueSettingsStore.saveRepeatMode(mode)
    }
}
