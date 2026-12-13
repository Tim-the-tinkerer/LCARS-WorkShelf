import AppKit
import Foundation

enum StorageMode: String {
    case iCloud = "ICLOUD"
    case local = "LOCAL"
    case acquiring = "ACQUIRING"
}

enum CloudVault {
    static let folderName = "LCARSNotebook"

    private static let lock = NSLock()
    private static var prepared = false
    private static var modeStorage: StorageMode = .local
    private static var waitingForDownload = false

    static var mode: StorageMode {
        lock.lock()
        defer { lock.unlock() }
        if waitingForDownload { return .acquiring }
        return modeStorage
    }

    static var usingICloud: Bool { mode == .iCloud || mode == .acquiring }

    static var libraryRoot: URL {
        lock.lock()
        let current = modeStorage
        lock.unlock()
        return current == .local ? localRoot : iCloudRoot
    }

    static var documentURL: URL {
        libraryRoot.appendingPathComponent("library.json")
    }

    static var mediaURL: URL {
        libraryRoot.appendingPathComponent("media", isDirectory: true)
    }

    static var localRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    static var iCloudRoot: URL {
        cloudDocs.appendingPathComponent(folderName, isDirectory: true)
    }

    static var cloudDocs: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    }

    static var isICloudSignedIn: Bool {
        FileManager.default.ubiquityIdentityToken != nil
            && FileManager.default.fileExists(atPath: cloudDocs.path)
    }

    @discardableResult
    static func prepare() -> String {
        lock.lock()
        defer { lock.unlock() }
        if prepared { return statusMessageLocked() }
        prepared = true

        if isICloudSignedIn {
            do {
                try FileManager.default.createDirectory(at: iCloudRoot, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(
                    at: iCloudRoot.appendingPathComponent("media", isDirectory: true),
                    withIntermediateDirectories: true
                )
                migrateLocalIfNeededLocked()
                modeStorage = .iCloud
                let document = iCloudRoot.appendingPathComponent("library.json")
                if itemExists(document), !isDownloaded(document) {
                    waitingForDownload = true
                    try? FileManager.default.startDownloadingUbiquitousItem(at: document)
                }
            } catch {
                modeStorage = .local
                waitingForDownload = false
            }
        } else {
            modeStorage = .local
            waitingForDownload = false
        }

        do {
            try FileManager.default.createDirectory(at: libraryRootLocked(), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: libraryRootLocked().appendingPathComponent("media", isDirectory: true),
                withIntermediateDirectories: true
            )
        } catch {
            // Directory creation is retried on write.
        }
        return statusMessageLocked()
    }

    static func markDownloadSettled() {
        lock.lock()
        waitingForDownload = false
        lock.unlock()
    }

    static func noteIdentityChange() {
        lock.lock()
        prepared = false
        lock.unlock()
        _ = prepare()
    }

    static func readDocument() -> Data? {
        let url = documentURL
        resolveConflicts(at: url)
        ensureLocal(url)
        return coordinatedRead(url)
    }

    static func writeDocument(_ data: Data) throws {
        let url = documentURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        resolveConflicts(at: url)
        try coordinatedWrite(data, to: url)
    }

    static func writeFile(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try coordinatedWrite(data, to: url)
    }

    static func readFile(at url: URL) -> Data? {
        ensureLocal(url)
        return coordinatedRead(url)
    }

    static func removeItem(at url: URL) {
        var coordinatorError: NSError?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forDeleting,
            error: &coordinatorError
        ) { dest in
            try? FileManager.default.removeItem(at: dest)
        }
    }

    static func ensureLocal(_ url: URL) {
        guard itemExists(url) else { return }
        guard isUbiquitous(url), !isDownloaded(url) else { return }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        let deadline = Date().addingTimeInterval(1.6)
        while Date() < deadline, !isDownloaded(url) {
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    static func isDownloaded(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if values?.isUbiquitousItem != true { return itemExists(url) }
        return values?.ubiquitousItemDownloadingStatus == URLUbiquitousItemDownloadingStatus.current
    }

    static func isDownloading(_ url: URL) -> Bool {
        guard isUbiquitous(url) else { return false }
        return !isDownloaded(url)
    }

    static func itemExists(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
    }

    static func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([libraryRoot])
    }

    // MARK: - Private

    private static func libraryRootLocked() -> URL {
        modeStorage == .local ? localRoot : iCloudRoot
    }

    private static func statusMessageLocked() -> String {
        switch modeStorage {
        case .iCloud:
            return waitingForDownload ? "ACQUIRING LIBRARY FROM ICLOUD" : "ICLOUD DRIVE ONLINE"
        case .local:
            return isICloudSignedIn ? "ICLOUD FAULT — LOCAL STORE" : "LOCAL STORE — ICLOUD SIGNED OUT"
        case .acquiring:
            return "ACQUIRING LIBRARY FROM ICLOUD"
        }
    }

    private static func migrateLocalIfNeededLocked() {
        let destination = iCloudRoot.appendingPathComponent("library.json")
        let source = localRoot.appendingPathComponent("library.json")
        guard FileManager.default.isReadableFile(atPath: source.path) else { return }
        if FileManager.default.isReadableFile(atPath: destination.path), isDownloaded(destination) {
            return
        }
        if itemExists(destination), !isDownloaded(destination) {
            return
        }
        try? FileManager.default.createDirectory(at: iCloudRoot, withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: source, to: destination)
        let localMedia = localRoot.appendingPathComponent("media", isDirectory: true)
        let cloudMedia = iCloudRoot.appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: cloudMedia, withIntermediateDirectories: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: localMedia, includingPropertiesForKeys: nil) {
            for file in files where !file.lastPathComponent.hasPrefix(".") {
                let dest = cloudMedia.appendingPathComponent(file.lastPathComponent)
                if !itemExists(dest) {
                    try? FileManager.default.copyItem(at: file, to: dest)
                }
            }
        }
    }

    private static func isUbiquitous(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true
    }

    private static func coordinatedRead(_ url: URL) -> Data? {
        var coordinatorError: NSError?
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { dest in
            data = try? Data(contentsOf: dest)
        }
        return data
    }

    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forReplacing,
            error: &coordinatorError
        ) { dest in
            do {
                try data.write(to: dest, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }

    private static func resolveConflicts(at url: URL) {
        guard itemExists(url) else { return }
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else {
            return
        }
        let current = NSFileVersion.currentVersionOfItem(at: url)
        let candidates = ([current].compactMap { $0 } + conflicts)
        let newest = candidates.max {
            ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast)
        }
        if let newest {
            _ = try? newest.replaceItem(at: url)
        }
        for version in conflicts {
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}

final class LibraryFilePresenter: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    var onChange: (() -> Void)?

    init(url: URL, onChange: @escaping () -> Void) {
        presentedItemURL = url
        let queue = OperationQueue()
        queue.name = "lcars.notebook.file-presenter"
        queue.maxConcurrentOperationCount = 1
        presentedItemOperationQueue = queue
        self.onChange = onChange
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    deinit {
        NSFileCoordinator.removeFilePresenter(self)
    }

    func presentedItemDidChange() {
        onChange?()
    }

    func presentedItemDidGain(_ version: NSFileVersion) {
        onChange?()
    }

    func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
    }
}
