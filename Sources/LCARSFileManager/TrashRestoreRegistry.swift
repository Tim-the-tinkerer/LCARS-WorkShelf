import Foundation

struct TrashPutBackInfo: Equatable {
    let originalDirectory: URL
    let name: String

    var destinationURL: URL {
        originalDirectory.appendingPathComponent(name)
    }

    var originalPathLabel: String {
        originalDirectory.path
    }
}

struct TrashRestoreRecord: Codable, Equatable {
    let trashedPath: String
    let originalDirectory: String
    let name: String
    let recordedAt: Date
}

/// Persists original locations for items moved to Trash via LCARS (and matching undo metadata).
enum TrashRestoreRegistry {
    private static let key = "lcars.trashRestoreRegistry"
    private static let maxRecords = 500

    static func record(trashedURL: URL, originalDirectory: URL, name: String) {
        let trashedPath = trashedURL.standardizedFileURL.path
        var records = loadRecords().filter { $0.trashedPath != trashedPath }
        records.insert(
            TrashRestoreRecord(
                trashedPath: trashedPath,
                originalDirectory: originalDirectory.standardizedFileURL.path,
                name: name,
                recordedAt: Date()
            ),
            at: 0
        )
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        save(records)
    }

    static func lookup(for trashedURL: URL) -> TrashPutBackInfo? {
        let path = trashedURL.standardizedFileURL.path
        guard let record = loadRecords().first(where: { $0.trashedPath == path }) else {
            return nil
        }
        return TrashPutBackInfo(
            originalDirectory: URL(fileURLWithPath: record.originalDirectory, isDirectory: true),
            name: record.name
        )
    }

    static func remove(trashedURL: URL) {
        let path = trashedURL.standardizedFileURL.path
        let records = loadRecords().filter { $0.trashedPath != path }
        save(records)
    }

    static func removeAll(withPaths paths: Set<String>) {
        guard !paths.isEmpty else { return }
        let records = loadRecords().filter { !paths.contains($0.trashedPath) }
        save(records)
    }

    static func clear() {
        FileManagerPreferences.defaults.removeObject(forKey: key)
    }

    private static func loadRecords() -> [TrashRestoreRecord] {
        guard let data = FileManagerPreferences.defaults.data(forKey: key),
              let records = try? JSONDecoder().decode([TrashRestoreRecord].self, from: data) else {
            return []
        }
        return records
    }

    private static func save(_ records: [TrashRestoreRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        FileManagerPreferences.defaults.set(data, forKey: key)
    }
}

@MainActor
enum TrashPutBackExecutor {
    enum PutBackError: LocalizedError {
        case noRestoreMetadata
        case finderDenied(String)
        case moveFailed(String)

        var errorDescription: String? {
            switch self {
            case .noRestoreMetadata:
                return "ORIGINAL LOCATION UNKNOWN — PUT BACK UNAVAILABLE"
            case .finderDenied(let message):
                return message
            case .moveFailed(let message):
                return message
            }
        }
    }

    static func putBackInfo(for trashedURL: URL, undoStack: LCARSUndoStack) -> TrashPutBackInfo? {
        if let info = TrashRestoreRegistry.lookup(for: trashedURL) {
            return info
        }
        return undoStackPutBackInfo(for: trashedURL, undoStack: undoStack)
    }

    static func canPutBack(for trashedURL: URL, undoStack: LCARSUndoStack) -> Bool {
        putBackInfo(for: trashedURL, undoStack: undoStack) != nil
    }

    @discardableResult
    static func putBack(
        trashedURL: URL,
        undoStack: LCARSUndoStack,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard TrashDirectoryLoader.automationStatus().isAuthorized else {
            throw PutBackError.finderDenied("FINDER AUTOMATION REQUIRED FOR TRASH")
        }

        guard let info = putBackInfo(for: trashedURL, undoStack: undoStack) else {
            throw PutBackError.noRestoreMetadata
        }

        var destination = info.destinationURL
        if fileManager.fileExists(atPath: destination.path) {
            destination = FileOperations.uniqueCopyDestination(
                for: destination,
                in: info.originalDirectory,
                fileManager: fileManager
            )
        }

        do {
            try fileManager.moveItem(at: trashedURL, to: destination)
        } catch {
            throw PutBackError.moveFailed(error.localizedDescription.uppercased())
        }

        TrashRestoreRegistry.remove(trashedURL: trashedURL)
        return destination
    }

    private static func undoStackPutBackInfo(for trashedURL: URL, undoStack: LCARSUndoStack) -> TrashPutBackInfo? {
        guard case .restoreFromTrash(let items) = undoStack.lastAction else { return nil }
        let path = trashedURL.standardizedFileURL.path
        guard let item = items.first(where: { $0.trashedURL.standardizedFileURL.path == path }) else {
            return nil
        }
        return TrashPutBackInfo(originalDirectory: item.originalDirectory, name: item.name)
    }
}