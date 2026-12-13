import Foundation

/// Clipboard, conflict dialogs, undo stack, and live transfer session — owned by `FileBrowserModel`.
/// The batch loop itself lives in Core `TransferCoordinator`.
@MainActor
final class TransferAndUndoCoordinator: ObservableObject {
    let undoStack = LCARSUndoStack()

    @Published var fileClipboard: FileClipboardState?
    @Published var movePickerURL = URL(fileURLWithPath: "/", isDirectory: true)
    @Published var movePickerEntries: [FileEntry] = []
    @Published var movePickerSourceName = ""
    @Published var movePickerSourceURLs: [URL] = []
    @Published var movePickerFilterText = ""
    @Published var pendingConflict: PendingConflict?
    @Published var transferStatusLine = ""
    @Published var transferProgress: TransferProgress?
    @Published var pendingReplacementStashes: [URL] = []

    var dragSourcePane: FilePaneID?
    var recentDropSignature: String?
    var recentDropTime: Date?
    var movePickerLoadTask: Task<Void, Never>?
    private var activeTransferCancellation: TransferCancellationToken?
    private var activeTransferTask: Task<Void, Never>?
    private var activeTransferSessionID = UUID()
    private var lastTransferProgressPublish = Date.distantPast

    private static let progressMinInterval: TimeInterval = 1.0 / 15.0

    var isTransferInProgress: Bool {
        activeTransferCancellation != nil
    }

    var canCancelTransfer: Bool {
        isTransferInProgress && (transferProgress?.isActive ?? true)
    }

    @discardableResult
    func requestCancel() -> Bool {
        guard let token = activeTransferCancellation else { return false }
        token.cancel()
        if !transferStatusLine.isEmpty {
            transferStatusLine = "CANCELLING TRANSFER..."
        }
        return true
    }

    func runTransfer(
        verb: String,
        total: Int,
        paneStatus: String? = nil,
        onStatus: @escaping @MainActor (String, Bool) -> Void,
        work: @escaping @Sendable (
            TransferCancellationToken, @escaping @Sendable (TransferProgress) -> Void
        ) -> TransferBatchResult,
        completion: @escaping @MainActor (TransferBatchResult) -> Void
    ) {
        activeTransferCancellation?.cancel()
        activeTransferTask?.cancel()

        let token = TransferCancellationToken()
        let sessionID = UUID()
        activeTransferCancellation = token
        activeTransferSessionID = sessionID
        lastTransferProgressPublish = .distantPast
        transferProgress = TransferProgress(
            completed: 0,
            total: total,
            currentName: "",
            successCount: 0,
            failureCount: 0,
            skippedCount: 0,
            phase: .running
        )
        transferStatusLine = total > 0 ? "\(verb) 0/\(total)..." : "\(verb)..."
        onStatus(transferStatusLine, true)
        if let paneStatus {
            onStatus(paneStatus, true)
        }

        let onProgress: @Sendable (TransferProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                if let line = self?.publishProgress(progress, verb: verb, sessionID: sessionID) {
                    onStatus(line, progress.isActive)
                }
            }
        }
        activeTransferTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                work(token, onProgress)
            }.value

            guard let self, isActiveSession(sessionID) else { return }
            clearSession()
            completion(result)
        }
    }

    /// Returns the status line when the pulse should paint; `nil` when throttled or stale.
    private func publishProgress(_ progress: TransferProgress, verb: String, sessionID: UUID) -> String? {
        guard isActiveSession(sessionID) else { return nil }

        if progress.phase == .running {
            let now = Date()
            if now.timeIntervalSince(lastTransferProgressPublish) < Self.progressMinInterval {
                return nil
            }
            lastTransferProgressPublish = now
        } else {
            lastTransferProgressPublish = Date()
        }

        transferProgress = progress
        let line = progress.statusLabel(verb: verb)
        transferStatusLine = line
        return line
    }

    private func isActiveSession(_ id: UUID) -> Bool {
        activeTransferCancellation != nil && activeTransferSessionID == id
    }

    func resetSession() {
        activeTransferCancellation?.cancel()
        activeTransferTask?.cancel()
        clearSession()
    }

    private func clearSession() {
        activeTransferCancellation = nil
        activeTransferTask = nil
        transferProgress = nil
    }

    func presentConflict(
        kind: PendingConflictKind,
        message: String,
        returnDialog: BrowserDialog?
    ) {
        pendingConflict = PendingConflict(kind: kind, message: message, returnDialog: returnDialog)
    }

    func clearConflict() {
        pendingConflict = nil
    }

    func setClipboard(_ state: FileClipboardState?) {
        fileClipboard = state
    }

    var movePickerPathDisplay: String {
        let components = movePickerURL.standardizedFileURL.path
            .split(separator: "/")
            .map(String.init)
        if components.isEmpty { return "/" }
        return "/ " + components.joined(separator: " / ").uppercased()
    }

    var movePickerDisplayedEntries: [FileEntry] {
        let directories = movePickerEntries
            .filter(\.isDirectory)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let query = movePickerFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return directories }
        return directories.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    func movePickerCanGoUp(rootURL: URL) -> Bool {
        movePickerURL.standardizedFileURL.path != rootURL.standardizedFileURL.path
    }

    var hasClipboardItems: Bool {
        guard let fileClipboard else { return false }
        return !fileClipboard.urls.isEmpty
    }

    func canPaste(into directory: URL, trashURL: URL) -> Bool {
        FileDestinationRules.canPaste(
            clipboard: fileClipboard,
            into: directory,
            trashURL: trashURL
        )
    }

    func cancelMovePickerLoad() {
        movePickerLoadTask?.cancel()
        movePickerLoadTask = nil
    }
}
