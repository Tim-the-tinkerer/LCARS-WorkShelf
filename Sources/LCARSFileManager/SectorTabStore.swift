import Foundation

struct FileSectorTab: Identifiable, Equatable, Codable {
    let id: UUID
    var title: String
    var currentURLPath: String
    var selectedURLPaths: [String]
    var primarySelectedURLPath: String?
    var selectionAnchorURLPath: String?
    var filterText: String

    var currentURL: URL {
        URL(fileURLWithPath: currentURLPath, isDirectory: true)
    }

    func selectedURLs() -> Set<URL> {
        Set(selectedURLPaths.map { URL(fileURLWithPath: $0) })
    }

    func primarySelectedURL() -> URL? {
        primarySelectedURLPath.map { URL(fileURLWithPath: $0) }
    }

    func selectionAnchorURL() -> URL? {
        selectionAnchorURLPath.map { URL(fileURLWithPath: $0) }
    }

    static func make(for url: URL, trashURL: URL) -> FileSectorTab {
        let standardized = url.standardizedFileURL
        return FileSectorTab(
            id: UUID(),
            title: title(for: standardized, trashURL: trashURL),
            currentURLPath: standardized.path,
            selectedURLPaths: [],
            primarySelectedURLPath: nil,
            selectionAnchorURLPath: nil,
            filterText: ""
        )
    }

    static func title(for url: URL, trashURL: URL) -> String {
        let standardized = url.standardizedFileURL
        if standardized == trashURL.standardizedFileURL { return "TRASH" }
        let name = standardized.lastPathComponent
        if name.isEmpty { return "ROOT" }
        return name.uppercased()
    }
}

enum SectorTabStore {
    static let maxTabs = 8
    private static let key = "lcars.sectorTabs"

    struct PersistedState: Codable {
        var tabs: [FileSectorTab]
        var activeTabID: UUID
    }

    static func load(
        fallbackURL: URL,
        trashURL: URL,
        defaults: UserDefaults = FileManagerPreferences.defaults,
        fileManager: FileManager = .default
    ) -> PersistedState {
        guard let data = defaults.data(forKey: key),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data),
              !state.tabs.isEmpty,
              state.tabs.contains(where: { $0.id == state.activeTabID }) else {
            let tab = FileSectorTab.make(for: fallbackURL, trashURL: trashURL)
            return PersistedState(tabs: [tab], activeTabID: tab.id)
        }

        let tabs = state.tabs.filter { tab in
            let path = tab.currentURLPath
            if path == trashURL.standardizedFileURL.path { return true }
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }

        if tabs.isEmpty {
            let tab = FileSectorTab.make(for: fallbackURL, trashURL: trashURL)
            return PersistedState(tabs: [tab], activeTabID: tab.id)
        }

        var activeTabID = state.activeTabID
        if !tabs.contains(where: { $0.id == activeTabID }) {
            activeTabID = tabs[0].id
        }

        return PersistedState(tabs: tabs, activeTabID: activeTabID)
    }

    static func save(_ state: PersistedState, defaults: UserDefaults = FileManagerPreferences.defaults) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key)
    }

    /// Decode without filesystem filtering — used by unit tests for round-trip checks.
    static func decode(_ data: Data) -> PersistedState? {
        try? JSONDecoder().decode(PersistedState.self, from: data)
    }

    static func encode(_ state: PersistedState) -> Data? {
        try? JSONEncoder().encode(state)
    }
}