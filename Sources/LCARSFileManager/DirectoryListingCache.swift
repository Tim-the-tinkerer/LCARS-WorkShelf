import Foundation

struct DirectoryListingResult: Equatable {
    let resolved: URL
    let entries: [FileEntry]
    let errorMessage: String?
}

/// LRU cache of directory listings keyed by path and hidden-file visibility.
enum DirectoryListingCache {
    private struct SortedSlice {
        let fingerprint: UInt64
        let entries: [FileEntry]
    }

    private struct Entry {
        let result: DirectoryListingResult
        let includeHiddenFiles: Bool
        var accessedAt: UInt64
        var sortedByKey: [String: SortedSlice] = [:]
    }

    private static var storage: [String: Entry] = [:]
    private static var accessCounter: UInt64 = 0
    private static let maxEntries = 96

    static func cacheKey(for url: URL, includeHiddenFiles: Bool) -> String {
        "\(url.standardizedFileURL.path)|h:\(includeHiddenFiles)"
    }

    private static func sortCacheKey(sortKey: FileSortKey, sortOrder: FileSortOrder) -> String {
        "\(sortKey.rawValue):\(sortOrder.rawValue)"
    }

    static func cachedResult(for url: URL, includeHiddenFiles: Bool) -> DirectoryListingResult? {
        let key = cacheKey(for: url, includeHiddenFiles: includeHiddenFiles)
        guard var entry = storage[key], entry.includeHiddenFiles == includeHiddenFiles else { return nil }
        touch(&entry)
        storage[key] = entry
        return entry.result
    }

    static func cachedSortedEntries(
        for url: URL,
        includeHiddenFiles: Bool,
        sortKey: FileSortKey,
        sortOrder: FileSortOrder,
        entries: [FileEntry]
    ) -> [FileEntry]? {
        let key = cacheKey(for: url, includeHiddenFiles: includeHiddenFiles)
        guard var entry = storage[key], entry.includeHiddenFiles == includeHiddenFiles else { return nil }
        let sortedKey = sortCacheKey(sortKey: sortKey, sortOrder: sortOrder)
        guard let slice = entry.sortedByKey[sortedKey],
              slice.fingerprint == entriesFingerprint(entries) else { return nil }
        touch(&entry)
        storage[key] = entry
        return slice.entries
    }

    static func store(_ result: DirectoryListingResult, for url: URL, includeHiddenFiles: Bool) {
        accessCounter += 1
        let key = cacheKey(for: url, includeHiddenFiles: includeHiddenFiles)
        storage[key] = Entry(
            result: result,
            includeHiddenFiles: includeHiddenFiles,
            accessedAt: accessCounter
        )
        trimIfNeeded()
    }

    static func storeSortedEntries(
        _ sorted: [FileEntry],
        for url: URL,
        includeHiddenFiles: Bool,
        sortKey: FileSortKey,
        sortOrder: FileSortOrder,
        sourceEntries: [FileEntry]
    ) {
        let key = cacheKey(for: url, includeHiddenFiles: includeHiddenFiles)
        guard var entry = storage[key] else { return }
        entry.sortedByKey[sortCacheKey(sortKey: sortKey, sortOrder: sortOrder)] = SortedSlice(
            fingerprint: entriesFingerprint(sourceEntries),
            entries: sorted
        )
        touch(&entry)
        storage[key] = entry
    }

    static func invalidate(for url: URL) {
        let path = url.standardizedFileURL.path
        storage = storage.filter { key, _ in
            !key.hasPrefix("\(path)|")
        }
    }

    static func invalidateAll() {
        storage.removeAll(keepingCapacity: true)
    }

    private static func touch(_ entry: inout Entry) {
        accessCounter += 1
        entry.accessedAt = accessCounter
    }

    private static func entriesFingerprint(_ entries: [FileEntry]) -> UInt64 {
        var hasher = Hasher()
        hasher.combine(entries.count)
        for entry in entries.prefix(12) {
            hasher.combine(entry.name)
            hasher.combine(entry.isDirectory)
            hasher.combine(entry.size ?? 0)
            hasher.combine(entry.modified.timeIntervalSince1970)
        }
        // Hasher.finalize() returns Int, which may be negative — use bitPattern to avoid a trap.
        return UInt64(bitPattern: Int64(truncatingIfNeeded: hasher.finalize()))
    }

    private static func trimIfNeeded() {
        while storage.count > maxEntries {
            guard let evictKey = storage.min(by: { $0.value.accessedAt < $1.value.accessedAt })?.key else {
                break
            }
            storage.removeValue(forKey: evictKey)
        }
    }
}

private actor DirectoryListingInFlight {
    static let shared = DirectoryListingInFlight()

    private var tasks: [String: Task<DirectoryListingResult, Never>] = [:]

    func load(
        key: String,
        url: URL,
        includeHiddenFiles: Bool,
        trashURL: URL
    ) async -> DirectoryListingResult {
        if let existing = tasks[key] {
            return await existing.value
        }

        let task = Task.detached(priority: .userInitiated) {
            DirectoryListingLoader.loadSync(
                at: url,
                includeHiddenFiles: includeHiddenFiles,
                trashURL: trashURL
            )
        }
        tasks[key] = task
        let result = await task.value
        tasks.removeValue(forKey: key)
        return result
    }
}

enum DirectoryListingLoader {
    static func load(
        at url: URL,
        includeHiddenFiles: Bool,
        trashURL: URL
    ) async -> DirectoryListingResult {
        let key = DirectoryListingCache.cacheKey(for: url, includeHiddenFiles: includeHiddenFiles)
        return await DirectoryListingInFlight.shared.load(
            key: key,
            url: url,
            includeHiddenFiles: includeHiddenFiles,
            trashURL: trashURL
        )
    }

    static func loadSync(
        at url: URL,
        includeHiddenFiles: Bool,
        trashURL: URL
    ) -> DirectoryListingResult {
        let fileManager = FileManager.default
        let trashPath = trashURL.path

        do {
            let resolved = url.standardizedFileURL
            guard resolved.path.hasPrefix("/") else {
                throw BrowserError.accessDenied
            }

            if resolved.path == trashPath {
                return DirectoryListingResult(
                    resolved: resolved,
                    entries: TrashDirectoryLoader.entries(),
                    errorMessage: nil
                )
            }

            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw BrowserError.notADirectory
            }

            var listingOptions: FileManager.DirectoryEnumerationOptions = []
            if !includeHiddenFiles {
                listingOptions.insert(.skipsHiddenFiles)
            }

            let urls = try fileManager.contentsOfDirectory(
                at: resolved,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: listingOptions
            )

            let entries = try urls.map { child -> FileEntry in
                let values = try child.resourceValues(forKeys: [
                    .isDirectoryKey, .fileSizeKey, .contentModificationDateKey,
                ])
                return FileEntry(
                    url: child,
                    name: child.lastPathComponent,
                    isDirectory: values.isDirectory ?? false,
                    size: values.isDirectory == true ? nil : Int64(values.fileSize ?? 0),
                    modified: values.contentModificationDate ?? .distantPast
                )
            }
            return DirectoryListingResult(resolved: resolved, entries: entries, errorMessage: nil)
        } catch {
            return DirectoryListingResult(
                resolved: url.standardizedFileURL,
                entries: [],
                errorMessage: error.localizedDescription.uppercased()
            )
        }
    }
}