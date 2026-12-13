import AppKit
import Foundation
import UniformTypeIdentifiers

public enum FileClipboardOperation: Equatable, Sendable {
    case copy
    case cut
}

public struct FileClipboardState: Equatable, Sendable {
    public let urls: [URL]
    public let operation: FileClipboardOperation

    public init(urls: [URL], operation: FileClipboardOperation) {
        self.urls = urls
        self.operation = operation
    }
}

public enum FileOperations {
    public static func isDescendant(_ url: URL, of ancestor: URL) -> Bool {
        let child = url.standardizedFileURL.path
        let parent = ancestor.standardizedFileURL.path
        guard !child.isEmpty, !parent.isEmpty else { return false }
        return child == parent || child.hasPrefix(parent + "/")
    }

    public static func canPaste(_ clipboard: FileClipboardState, into destinationDirectory: URL) -> Bool {
        let destination = destinationDirectory.standardizedFileURL
        guard destination.hasDirectoryPath else { return false }

        for source in clipboard.urls {
            let standardized = source.standardizedFileURL
            guard standardized.path.hasPrefix("/") else { return false }

            if clipboard.operation == .cut {
                let parent = standardized.deletingLastPathComponent().standardizedFileURL
                if parent == destination { return false }
                if standardized.hasDirectoryPath, isDescendant(destination, of: standardized) {
                    return false
                }
            }
        }
        return true
    }

    public static func uniqueCopyDestination(
        for source: URL,
        in directory: URL,
        fileManager: FileManager = .default
    ) -> URL {
        let filename = source.lastPathComponent
        let initial = directory.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: initial.path) else { return initial }

        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension

        for index in 1...999 {
            let suffix = index == 1 ? " copy" : " copy \(index)"
            let candidateName: String
            if ext.isEmpty {
                candidateName = base + suffix
            } else {
                candidateName = base + suffix + "." + ext
            }
            let candidate = directory.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        return directory.appendingPathComponent("\(base) copy \(UUID().uuidString.prefix(6))")
    }

    public static func proposedDuplicateDestination(for source: URL, in directory: URL) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        let name = ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)"
        return directory.appendingPathComponent(name)
    }

    public static func destinationURL(for source: URL, in directory: URL) -> URL {
        directory.appendingPathComponent(source.lastPathComponent)
    }

    public static func destinationExists(
        for source: URL,
        in directory: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        fileManager.fileExists(atPath: destinationURL(for: source, in: directory).path)
    }

    public static func conflictingSources(
        in clipboard: FileClipboardState,
        destinationDirectory: URL,
        fileManager: FileManager = .default
    ) -> [URL] {
        clipboard.urls.filter {
            destinationExists(for: $0, in: destinationDirectory, fileManager: fileManager)
        }
    }

    public static func conflictingDuplicateSources(
        _ sources: [URL],
        in directory: URL,
        fileManager: FileManager = .default
    ) -> [URL] {
        sources.filter {
            let proposed = proposedDuplicateDestination(for: $0, in: directory)
            return fileManager.fileExists(atPath: proposed.path)
        }
    }

    public static func conflictMessage(
        for sources: [URL],
        in destinationDirectory: URL,
        action: String
    ) -> String? {
        guard !sources.isEmpty else { return nil }
        let folderLabel = destinationDirectory.lastPathComponent.isEmpty
            ? "ROOT"
            : destinationDirectory.lastPathComponent.uppercased()

        if sources.count == 1 {
            let name = sources[0].lastPathComponent.uppercased()
            return "\"\(name)\" ALREADY EXISTS IN \(folderLabel). CHOOSE HOW TO \(action)."
        }

        let names = sources.map { $0.lastPathComponent.uppercased() }.joined(separator: ", ")
        return "\(sources.count) ITEMS ALREADY EXIST IN \(folderLabel): \(names). CHOOSE HOW TO \(action)."
    }

    /// One successful transfer. When `replacedBackup` is set, the previous destination
    /// content was moved aside transactionally and should be restored on undo (or discarded
    /// when the undo action is superseded).
    public struct TransferPair: Equatable, Sendable {
        public let source: URL
        public let destination: URL
        public let replacedBackup: URL?

        public init(source: URL, destination: URL, replacedBackup: URL? = nil) {
            self.source = source
            self.destination = destination
            self.replacedBackup = replacedBackup
        }
    }

    @discardableResult
    public static func paste(
        clipboard: FileClipboardState,
        into destinationDirectory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default
    ) throws -> [TransferPair] {
        guard canPaste(clipboard, into: destinationDirectory) else {
            throw FileOperationError.invalidDestination
        }

        var results: [TransferPair] = []
        for source in clipboard.urls {
            if let target = try transfer(
                source: source,
                to: destinationDirectory,
                operation: clipboard.operation,
                conflictResolution: conflictResolution,
                fileManager: fileManager
            ) {
                results.append(target)
            }
        }
        return results
    }

    @discardableResult
    public static func duplicate(
        _ source: URL,
        in directory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default
    ) throws -> TransferPair? {
        let proposed = proposedDuplicateDestination(for: source, in: directory)
        if fileManager.fileExists(atPath: proposed.path) {
            guard let conflictResolution else { return nil }
            switch conflictResolution {
            case .skip:
                return nil
            case .keepBoth:
                let destination = uniqueCopyDestination(for: source, in: directory, fileManager: fileManager)
                try fileManager.copyItem(at: source, to: destination)
                return TransferPair(
                    source: source.standardizedFileURL,
                    destination: destination.standardizedFileURL
                )
            case .replace:
                let backup = try replaceTransactional(
                    source: source,
                    destination: proposed,
                    operation: .copy,
                    fileManager: fileManager
                )
                return TransferPair(
                    source: source.standardizedFileURL,
                    destination: proposed.standardizedFileURL,
                    replacedBackup: backup
                )
            }
        }

        try fileManager.copyItem(at: source, to: proposed)
        return TransferPair(
            source: source.standardizedFileURL,
            destination: proposed.standardizedFileURL
        )
    }

    @discardableResult
    public static func move(
        _ source: URL,
        to destinationDirectory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default
    ) throws -> TransferPair? {
        let clipboard = FileClipboardState(urls: [source], operation: .cut)
        guard canPaste(clipboard, into: destinationDirectory) else {
            throw FileOperationError.invalidDestination
        }
        return try transfer(
            source: source,
            to: destinationDirectory,
            operation: .cut,
            conflictResolution: conflictResolution,
            fileManager: fileManager
        )
    }

    @discardableResult
    private static func transfer(
        source: URL,
        to destinationDirectory: URL,
        operation: FileClipboardOperation,
        conflictResolution: ConflictResolution?,
        fileManager: FileManager
    ) throws -> TransferPair? {
        let destination = destinationURL(for: source, in: destinationDirectory)
        let exists = fileManager.fileExists(atPath: destination.path)

        if exists {
            guard let conflictResolution else {
                if operation == .copy {
                    let target = uniqueCopyDestination(for: source, in: destinationDirectory, fileManager: fileManager)
                    try copyItem(from: source, to: target, operation: .copy, fileManager: fileManager)
                    return TransferPair(
                        source: source.standardizedFileURL,
                        destination: target.standardizedFileURL
                    )
                }
                throw FileOperationError.destinationExists(destination.lastPathComponent)
            }

            switch conflictResolution {
            case .skip:
                return nil
            case .keepBoth:
                let target = uniqueCopyDestination(for: source, in: destinationDirectory, fileManager: fileManager)
                try copyItem(from: source, to: target, operation: operation, fileManager: fileManager)
                return TransferPair(
                    source: source.standardizedFileURL,
                    destination: target.standardizedFileURL
                )
            case .replace:
                let backup = try replaceTransactional(
                    source: source,
                    destination: destination,
                    operation: operation,
                    fileManager: fileManager
                )
                return TransferPair(
                    source: source.standardizedFileURL,
                    destination: destination.standardizedFileURL,
                    replacedBackup: backup
                )
            }
        }

        try copyItem(from: source, to: destination, operation: operation, fileManager: fileManager)
        return TransferPair(
            source: source.standardizedFileURL,
            destination: destination.standardizedFileURL
        )
    }

    /// Moves the existing destination aside, then copies or moves the source into place.
    /// On failure the original destination is restored. The stash URL is returned for undo.
    private static func replaceTransactional(
        source: URL,
        destination: URL,
        operation: FileClipboardOperation,
        fileManager: FileManager
    ) throws -> URL {
        let parent = destination.deletingLastPathComponent()
        let stashName = ReplacementStash.makeFileName(originalLastPathComponent: destination.lastPathComponent)
        let stashURL = parent.appendingPathComponent(stashName)

        // Same-directory move is typically rename-atomic on the volume and avoids
        // cross-device copy failure that would leave the original already deleted.
        try fileManager.moveItem(at: destination, to: stashURL)
        let standardized = stashURL.standardizedFileURL
        // Register immediately so a crash mid-transfer still offers recovery on relaunch.
        ReplacementStashRegistry.record(standardized)

        do {
            try copyItem(from: source, to: destination, operation: operation, fileManager: fileManager)
            return standardized
        } catch {
            if fileManager.fileExists(atPath: destination.path) {
                try? fileManager.removeItem(at: destination)
            }
            // Only unregister when the original is successfully restored into place.
            // If restoration fails, leave the registry entry so the next launch can recover.
            if !fileManager.fileExists(atPath: destination.path) {
                do {
                    try fileManager.moveItem(at: stashURL, to: destination)
                    ReplacementStashRegistry.remove(standardized)
                } catch {
                    // Stash remains on disk and registered for recovery.
                }
            }
            throw error
        }
    }

    private static func copyItem(
        from source: URL,
        to destination: URL,
        operation: FileClipboardOperation,
        fileManager: FileManager
    ) throws {
        switch operation {
        case .copy:
            try fileManager.copyItem(at: source, to: destination)
        case .cut:
            try fileManager.moveItem(at: source, to: destination)
        }
    }

    public static func writeToSystemPasteboard(urls: [URL]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard !urls.isEmpty else { return }
        pasteboard.writeObjects(urls as [NSURL])
    }

    public static func clearSystemPasteboard() {
        NSPasteboard.general.clearContents()
    }

    @discardableResult
    public static func trash(
        _ source: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        var resultingItemURL: NSURL?
        try fileManager.trashItem(at: source, resultingItemURL: &resultingItemURL)
        return (resultingItemURL as URL?)?.standardizedFileURL ?? source.standardizedFileURL
    }

    public static func permanentlyDelete(
        _ source: URL,
        fileManager: FileManager = .default
    ) throws {
        try fileManager.removeItem(at: source)
    }

    public static func urlsFromDropProviders(_ providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers {
            if let url = await loadFileURL(from: provider) {
                urls.append(url.standardizedFileURL)
            }
        }
        return urls
    }

    private static func loadFileURL(from provider: NSItemProvider) async -> URL? {
        let type = UTType.fileURL.identifier
        guard provider.hasItemConformingToTypeIdentifier(type) else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data, let path = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: URL(fileURLWithPath: path))
                } else if let string = item as? String {
                    continuation.resume(returning: URL(fileURLWithPath: string))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

public enum FileOperationError: LocalizedError, Equatable {
    case nothingSelected
    case clipboardEmpty
    case invalidDestination
    case destinationExists(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .nothingSelected:
            return "SELECT AN ENTRY FIRST"
        case .clipboardEmpty:
            return "CLIPBOARD EMPTY"
        case .invalidDestination:
            return "CANNOT PASTE INTO THIS LOCATION"
        case .destinationExists(let name):
            return "ALREADY EXISTS: \(name.uppercased())"
        case .failed(let message):
            return message
        }
    }
}
