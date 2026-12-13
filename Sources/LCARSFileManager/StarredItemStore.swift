import Foundation

struct StarredItem: Codable, Identifiable, Hashable {
    let id: UUID
    var label: String
    let path: String
    let isDirectory: Bool

    var url: URL { URL(fileURLWithPath: path) }

    init(id: UUID = UUID(), label: String, url: URL, isDirectory: Bool) {
        self.id = id
        self.label = label
        self.path = url.standardizedFileURL.path
        self.isDirectory = isDirectory
    }
}

enum StarredItemStore {
    private static let key = "lcars.starredItems"
    private static let maxItems = 48

    static func load() -> [StarredItem] {
        guard let data = FileManagerPreferences.defaults.data(forKey: key),
              let items = try? JSONDecoder().decode([StarredItem].self, from: data) else {
            return []
        }
        return items.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func toggle(entry: FileEntry) -> (items: [StarredItem], starred: Bool) {
        let path = entry.url.standardizedFileURL.path
        var items = load()
        if let index = items.firstIndex(where: { $0.path == path }) {
            items.remove(at: index)
            save(items)
            return (items, false)
        }

        let label = entry.name.uppercased()
        items.insert(
            StarredItem(label: label, url: entry.url, isDirectory: entry.isDirectory),
            at: 0
        )
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        save(items)
        return (items, true)
    }

    static func isStarred(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return load().contains { $0.path == path }
    }

    static func remove(_ id: UUID) -> [StarredItem] {
        let items = load().filter { $0.id != id }
        save(items)
        return items
    }

    private static func save(_ items: [StarredItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        FileManagerPreferences.defaults.set(data, forKey: key)
    }
}