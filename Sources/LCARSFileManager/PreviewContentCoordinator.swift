import AppKit
import Foundation

/// Non-media preview payload (images, documents, archives) — owned by `FileBrowserModel`.
/// Audio/video queue and playback live in `MediaSessionStore`.
@MainActor
final class PreviewContentCoordinator: ObservableObject {
    @Published var showingPreview = false
    @Published var previewTitle = ""
    @Published var previewContent = ""
    @Published var previewImage: NSImage?
    @Published var previewNote = ""
    @Published var previewImageIndex: Int?
    @Published var previewDocumentURL: URL?
    @Published var previewDocumentKind: PreviewDocumentKind?
    @Published var previewAttributedText: NSAttributedString?
    @Published var previewArchiveURL: URL?
    @Published var previewArchiveListing: ArchivePreviewResult?

    var previewDebounceTask: Task<Void, Never>?
    var previewRequestGeneration: UInt64 = 0

    static let debounceNanoseconds: UInt64 = 150_000_000

    func cancelPendingPreview() {
        previewDebounceTask?.cancel()
        previewDebounceTask = nil
        previewRequestGeneration &+= 1
    }

    /// Debounced selection preview. Immediate loads skip the timer; `load` must still
    /// invalidate in-flight work (via `beginPreviewRequest`) when it starts.
    func schedulePreview(
        _ entry: FileEntry,
        immediate: Bool,
        stillCurrent: @escaping (URL) -> FileEntry?,
        load: @escaping (FileEntry) -> Void
    ) {
        if immediate {
            load(entry)
            return
        }

        let generation = beginPreviewRequest()
        let targetURL = entry.url.standardizedFileURL
        previewDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled else { return }
            guard generation == previewRequestGeneration else { return }
            guard let current = stillCurrent(targetURL) else { return }
            load(current)
        }
    }

    /// Bumps the generation so in-flight debounce / loads become stale. Returns the new generation.
    @discardableResult
    func beginPreviewRequest() -> UInt64 {
        previewDebounceTask?.cancel()
        previewDebounceTask = nil
        previewRequestGeneration &+= 1
        return previewRequestGeneration
    }

    func clearDocumentState() {
        previewContent = ""
        previewImage = nil
        previewNote = ""
        previewImageIndex = nil
        previewDocumentURL = nil
        previewDocumentKind = nil
        previewAttributedText = nil
        previewArchiveURL = nil
        previewArchiveListing = nil
    }

    func closePreview() {
        showingPreview = false
        clearDocumentState()
    }

    func applyImage(title: String, image: NSImage, note: String, index: Int?) {
        previewTitle = title
        previewImage = image
        previewContent = ""
        previewNote = note
        previewImageIndex = index
    }

    func applyArchiveShell(title: String, url: URL, note: String) {
        previewTitle = title
        previewArchiveURL = url
        previewNote = note
        showingPreview = true
    }

    func applyArchiveListing(_ listing: ArchivePreviewResult, for url: URL) -> Bool {
        guard previewArchiveURL == url else { return false }
        previewArchiveListing = listing
        previewNote = listing.summaryNote
        return true
    }

    var isImagePreviewActive: Bool {
        showingPreview && previewImage != nil
    }

    var isArchivePreviewActive: Bool {
        showingPreview && previewArchiveURL != nil
    }

    var isDocumentPreviewActive: Bool {
        showingPreview && previewDocumentKind != nil
    }

    func isImageGalleryActive(galleryCount: Int) -> Bool {
        isImagePreviewActive && galleryCount > 1
    }

    /// Stable identity for the active preview payload — forces view refresh when switching files.
    func contentID(selectedURL: URL?, audioURL: URL?, videoURL: URL?) -> String {
        if let url = previewArchiveURL { return "archive:\(url.standardizedFileURL.path)" }
        if let url = videoURL { return "video:\(url.standardizedFileURL.path)" }
        if let url = audioURL { return "audio:\(url.standardizedFileURL.path)" }
        if let url = previewDocumentURL { return "doc:\(url.standardizedFileURL.path)" }
        if previewImage != nil, let url = selectedURL {
            return "image:\(url.standardizedFileURL.path)"
        }
        if let url = selectedURL, previewDocumentKind == .plainText {
            return "text:\(url.standardizedFileURL.path)"
        }
        return "none"
    }

    func imagePositionLabel(galleryCount: Int) -> String {
        guard let previewImageIndex, galleryCount > 0,
              previewImageIndex >= 0, previewImageIndex < galleryCount else {
            return ""
        }
        return "\(previewImageIndex + 1) / \(galleryCount)"
    }
}
