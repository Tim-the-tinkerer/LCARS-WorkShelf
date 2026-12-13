import Foundation

public enum UndoAction: Equatable, Sendable {
    case restoreFromTrash(items: [TrashedItem])
    case moveBack(pairs: [MovedPair])
    case removeCreated(items: [CreatedItem])

    public struct TrashedItem: Equatable, Sendable {
        public let originalDirectory: URL
        public let name: String
        public let trashedURL: URL

        public init(originalDirectory: URL, name: String, trashedURL: URL) {
            self.originalDirectory = originalDirectory
            self.name = name
            self.trashedURL = trashedURL
        }
    }

    public struct MovedPair: Equatable, Sendable {
        public let from: URL
        public let to: URL
        /// When the move replaced an existing item, path of the stashed original.
        public let replacedBackup: URL?

        public init(from: URL, to: URL, replacedBackup: URL? = nil) {
            self.from = from
            self.to = to
            self.replacedBackup = replacedBackup
        }
    }

    public struct CreatedItem: Equatable, Sendable {
        public let url: URL
        /// When the copy/duplicate replaced an existing item, path of the stashed original.
        public let replacedBackup: URL?

        public init(url: URL, replacedBackup: URL? = nil) {
            self.url = url
            self.replacedBackup = replacedBackup
        }
    }
}

@MainActor
public final class LCARSUndoStack {
    public private(set) var lastAction: UndoAction?

    public init() {}

    public var canUndo: Bool { lastAction != nil }

    public var statusLabel: String {
        guard let lastAction else { return "" }
        switch lastAction {
        case .restoreFromTrash(let items):
            return "UNDO TRASH (\(items.count))"
        case .moveBack(let pairs):
            return "UNDO MOVE (\(pairs.count))"
        case .removeCreated(let items):
            return "UNDO COPY (\(items.count))"
        }
    }

    public func record(_ action: UndoAction) {
        discardReplacementBackups(in: lastAction)
        lastAction = action
    }

    public func clear() {
        discardReplacementBackups(in: lastAction)
        lastAction = nil
    }

    public func performUndo(fileManager: FileManager = .default) throws -> String {
        guard let action = lastAction else {
            throw UndoError.nothingToUndo
        }
        // Take ownership so a throw mid-undo does not leave a half-applied action
        // that would delete remaining backups on the next record/clear.
        lastAction = nil

        switch action {
        case .restoreFromTrash(let items):
            var restored = 0
            for item in items {
                let destination = item.originalDirectory.appendingPathComponent(item.name)
                if fileManager.fileExists(atPath: destination.path) {
                    let unique = FileOperations.uniqueCopyDestination(
                        for: destination,
                        in: item.originalDirectory,
                        fileManager: fileManager
                    )
                    try fileManager.moveItem(at: item.trashedURL, to: unique)
                } else {
                    try fileManager.moveItem(at: item.trashedURL, to: destination)
                }
                restored += 1
            }
            return "RESTORED \(restored) ITEM(S) FROM TRASH"

        case .moveBack(let pairs):
            for pair in pairs.reversed() {
                if fileManager.fileExists(atPath: pair.from.path) {
                    let parent = pair.to.deletingLastPathComponent()
                    let unique = FileOperations.uniqueCopyDestination(
                        for: pair.from,
                        in: parent,
                        fileManager: fileManager
                    )
                    try fileManager.moveItem(at: pair.to, to: unique)
                } else {
                    try fileManager.moveItem(at: pair.to, to: pair.from)
                }
                try restoreReplacementBackup(
                    backup: pair.replacedBackup,
                    to: pair.to,
                    fileManager: fileManager
                )
            }
            return "UNDID MOVE OF \(pairs.count) ITEM(S)"

        case .removeCreated(let items):
            var removed = 0
            for item in items {
                if fileManager.fileExists(atPath: item.url.path) {
                    try fileManager.removeItem(at: item.url)
                    removed += 1
                }
                try restoreReplacementBackup(
                    backup: item.replacedBackup,
                    to: item.url,
                    fileManager: fileManager
                )
            }
            return "REMOVED \(removed) COPIED ITEM(S)"
        }
    }

    private func restoreReplacementBackup(
        backup: URL?,
        to originalDestination: URL,
        fileManager: FileManager
    ) throws {
        guard let backup else { return }
        guard fileManager.fileExists(atPath: backup.path) else {
            // Already gone — safe to drop a stale registry entry.
            ReplacementStashRegistry.removeIfAbsent(backup, fileManager: fileManager)
            return
        }

        if fileManager.fileExists(atPath: originalDestination.path) {
            let parent = originalDestination.deletingLastPathComponent()
            let unique = FileOperations.uniqueCopyDestination(
                for: originalDestination,
                in: parent,
                fileManager: fileManager
            )
            try fileManager.moveItem(at: backup, to: unique)
        } else {
            try fileManager.moveItem(at: backup, to: originalDestination)
        }
        // Only unregister after the stash path is no longer present.
        ReplacementStashRegistry.removeIfAbsent(backup, fileManager: fileManager)
    }

    /// Drops stashed replaced items when an undo action is superseded or cleared.
    private func discardReplacementBackups(in action: UndoAction?, fileManager: FileManager = .default) {
        guard let action else { return }
        switch action {
        case .removeCreated(let items):
            for item in items {
                if let backup = item.replacedBackup {
                    // Unregister only if deletion succeeds (path gone).
                    ReplacementStashRegistry.deleteAndUnregister(backup, fileManager: fileManager)
                }
            }
        case .moveBack(let pairs):
            for pair in pairs {
                if let backup = pair.replacedBackup {
                    ReplacementStashRegistry.deleteAndUnregister(backup, fileManager: fileManager)
                }
            }
        case .restoreFromTrash:
            break
        }
    }
}

public enum UndoError: LocalizedError {
    case nothingToUndo
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .nothingToUndo: return "NOTHING TO UNDO"
        case .failed(let message): return message
        }
    }
}
