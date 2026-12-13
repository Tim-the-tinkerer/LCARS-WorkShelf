import Foundation

/// Hidden same-directory backups created during transactional Replace.
public enum ReplacementStash {
    public static let namePrefix = ".lcars-replaced-"

    public static func isStashFileName(_ name: String) -> Bool {
        name.hasPrefix(namePrefix)
    }

    public static func makeFileName(originalLastPathComponent: String) -> String {
        "\(namePrefix)\(UUID().uuidString)-\(originalLastPathComponent)"
    }

    /// Extract the original file name from a stash basename (after the UUID segment).
    public static func originalFileName(from stashFileName: String) -> String? {
        guard isStashFileName(stashFileName) else { return nil }
        let rest = stashFileName.dropFirst(namePrefix.count)
        // UUID string is 36 characters: 8-4-4-4-12
        guard rest.count > 37 else { return nil }
        let uuidEnd = rest.index(rest.startIndex, offsetBy: 36)
        guard rest[uuidEnd] == "-" else { return nil }
        let original = String(rest[rest.index(after: uuidEnd)...])
        return original.isEmpty ? nil : original
    }

    /// Destination path the stash should restore to (sibling with original name).
    public static func originalURL(for stashURL: URL) -> URL? {
        guard let name = originalFileName(from: stashURL.lastPathComponent) else { return nil }
        return stashURL.deletingLastPathComponent().appendingPathComponent(name)
    }
}

/// Persists stash paths so a crash or quit without undo can still recover them after relaunch.
public enum ReplacementStashRegistry {
    private static let key = "lcars.replacementStashPaths"

    public static func record(_ url: URL, defaults: UserDefaults = FileManagerPreferences.defaults) {
        var paths = loadPaths(defaults: defaults)
        let path = url.standardizedFileURL.path
        if !paths.contains(path) {
            paths.append(path)
            defaults.set(paths, forKey: key)
        }
    }

    public static func remove(_ url: URL, defaults: UserDefaults = FileManagerPreferences.defaults) {
        var paths = loadPaths(defaults: defaults)
        let path = url.standardizedFileURL.path
        let before = paths.count
        paths.removeAll { $0 == path }
        if paths.count != before {
            defaults.set(paths, forKey: key)
        }
    }

    /// Unregisters only when the stash path is no longer present on disk.
    @discardableResult
    public static func removeIfAbsent(
        _ url: URL,
        fileManager: FileManager = .default,
        defaults: UserDefaults = FileManagerPreferences.defaults
    ) -> Bool {
        guard !fileManager.fileExists(atPath: url.standardizedFileURL.path) else {
            return false
        }
        remove(url, defaults: defaults)
        return true
    }

    /// Deletes the stash if present; unregisters only after confirming it is gone.
    @discardableResult
    public static func deleteAndUnregister(
        _ url: URL,
        fileManager: FileManager = .default,
        defaults: UserDefaults = FileManagerPreferences.defaults
    ) -> Bool {
        let standardized = url.standardizedFileURL
        if fileManager.fileExists(atPath: standardized.path) {
            try? fileManager.removeItem(at: standardized)
        }
        return removeIfAbsent(standardized, fileManager: fileManager, defaults: defaults)
    }

    public static func removeAll(_ urls: [URL], defaults: UserDefaults = FileManagerPreferences.defaults) {
        guard !urls.isEmpty else { return }
        let removeSet = Set(urls.map { $0.standardizedFileURL.path })
        var paths = loadPaths(defaults: defaults)
        paths.removeAll { removeSet.contains($0) }
        defaults.set(paths, forKey: key)
    }

    /// Stashes that still exist on disk (orphans after quit/crash).
    public static func loadExisting(
        fileManager: FileManager = .default,
        defaults: UserDefaults = FileManagerPreferences.defaults
    ) -> [URL] {
        let paths = loadPaths(defaults: defaults)
        var existing: [URL] = []
        var survivors: [String] = []
        for path in paths {
            if fileManager.fileExists(atPath: path) {
                existing.append(URL(fileURLWithPath: path))
                survivors.append(path)
            }
        }
        // Prune missing paths so the registry does not grow forever.
        if survivors.count != paths.count {
            defaults.set(survivors, forKey: key)
        }
        return existing
    }

    public static func clear(defaults: UserDefaults = FileManagerPreferences.defaults) {
        defaults.removeObject(forKey: key)
    }

    private static func loadPaths(defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }
}
