import Foundation

public struct RecentFolder: Codable, Identifiable, Hashable {
    public let id: UUID
    public internal(set) var label: String
    public let path: String
    var lastVisited: Date

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    init(id: UUID = UUID(), label: String, url: URL, lastVisited: Date = Date()) {
        self.id = id
        self.label = label
        self.path = url.standardizedFileURL.path
        self.lastVisited = lastVisited
    }
}

enum RecentFolderStore {
    private static let key = "lcars.recentFolders"
    private static let maxFolders = 5

    static func load() -> [RecentFolder] {
        guard let data = FileManagerPreferences.defaults.data(forKey: key),
              let folders = try? JSONDecoder().decode([RecentFolder].self, from: data) else {
            return []
        }
        return folders.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func record(_ url: URL, excluding excludedPaths: Set<String> = []) -> [RecentFolder] {
        let standardized = url.standardizedFileURL
        let path = standardized.path
        guard standardized.hasDirectoryPath,
              FileManager.default.fileExists(atPath: path),
              !excludedPaths.contains(path) else {
            return load()
        }

        var folders = load().filter { $0.path != path }
        let label = displayLabel(for: standardized)
        folders.insert(RecentFolder(label: label, url: standardized), at: 0)
        if folders.count > maxFolders {
            folders = Array(folders.prefix(maxFolders))
        }
        save(folders)
        return folders
    }

    static func remove(_ id: UUID) -> [RecentFolder] {
        let folders = load().filter { $0.id != id }
        save(folders)
        return folders
    }

    private static func displayLabel(for url: URL) -> String {
        let name = url.lastPathComponent
        if name.isEmpty { return "/" }
        return name.uppercased()
    }

    private static func save(_ folders: [RecentFolder]) {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        FileManagerPreferences.defaults.set(data, forKey: key)
    }
}