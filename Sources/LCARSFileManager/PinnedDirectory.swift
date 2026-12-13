import Foundation

struct PinnedDirectory: Codable, Identifiable, Hashable {
    let id: UUID
    var label: String
    let path: String

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    init(id: UUID = UUID(), label: String, url: URL) {
        self.id = id
        self.label = label
        self.path = url.standardizedFileURL.path
    }
}

enum PinnedDirectoryStore {
    private static let key = "lcars.pinnedDirectories"

    static func load() -> [PinnedDirectory] {
        guard let data = FileManagerPreferences.defaults.data(forKey: key),
              let pins = try? JSONDecoder().decode([PinnedDirectory].self, from: data) else {
            return []
        }
        return pins.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func save(_ pins: [PinnedDirectory]) {
        guard let data = try? JSONEncoder().encode(pins) else { return }
        FileManagerPreferences.defaults.set(data, forKey: key)
    }
}