import Foundation

struct LocationShortcut: Codable, Identifiable, Hashable {
    let id: UUID
    var label: String
    var path: String

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    init(id: UUID = UUID(), label: String, url: URL) {
        self.id = id
        self.label = label
        self.path = url.standardizedFileURL.path
    }
}

enum LocationShortcutStore {
    private static let key = "lcars.locationShortcuts"

    static func load(home: URL) -> [LocationShortcut] {
        if let data = FileManagerPreferences.defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([LocationShortcut].self, from: data),
           !saved.isEmpty {
            return saved
        }
        return defaults(home: home)
    }

    static func save(_ shortcuts: [LocationShortcut]) {
        guard let data = try? JSONEncoder().encode(shortcuts) else { return }
        FileManagerPreferences.defaults.set(data, forKey: key)
    }

    static func defaults(home: URL) -> [LocationShortcut] {
        let candidates: [(String, URL)] = [
            ("ROOT", URL(fileURLWithPath: "/", isDirectory: true)),
            ("HOME", home),
            ("APPLICATIONS", URL(fileURLWithPath: "/Applications", isDirectory: true)),
            ("USERS", URL(fileURLWithPath: "/Users", isDirectory: true)),
            ("VOLUMES", URL(fileURLWithPath: "/Volumes", isDirectory: true)),
            ("DOCUMENTS", home.appendingPathComponent("Documents")),
            ("DOWNLOADS", home.appendingPathComponent("Downloads")),
            ("DESKTOP", home.appendingPathComponent("Desktop")),
            ("PICTURES", home.appendingPathComponent("Pictures")),
            ("MUSIC", home.appendingPathComponent("Music")),
            ("MOVIES", home.appendingPathComponent("Movies")),
        ]
        return candidates.map { LocationShortcut(label: $0.0, url: $0.1) }
    }
}