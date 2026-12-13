import Foundation

enum FileSortKey: String, CaseIterable, Identifiable {
    case name = "NAME"
    case size = "SIZE"
    case date = "DATE"

    var id: String { rawValue }
}

enum FileSortOrder: String, Codable {
    case ascending
    case descending

    var indicator: String {
        self == .ascending ? "↑" : "↓"
    }
}

enum ListDensity: String, CaseIterable, Identifiable {
    case list = "LIST"
    case compact = "COMPACT"

    var id: String { rawValue }
}

enum ListViewSettingsStore {
    private static let sortKeyKey = "lcars.fileSortKey"
    private static let sortOrderKey = "lcars.fileSortOrder"
    private static let densityKey = "lcars.listDensity"
    private static let hiddenKey = "lcars.showHiddenFiles"
    private static let thumbnailsKey = "lcars.showThumbnails"
    private static let dualPaneKey = "lcars.dualPaneEnabled"
    private static let secondaryPaneURLKey = "lcars.secondaryPaneURLPath"

    static func loadSortKey() -> FileSortKey {
        guard let raw = FileManagerPreferences.defaults.string(forKey: sortKeyKey),
              let key = FileSortKey(rawValue: raw) else {
            return .name
        }
        return key
    }

    static func saveSortKey(_ key: FileSortKey) {
        FileManagerPreferences.defaults.set(key.rawValue, forKey: sortKeyKey)
    }

    static func loadSortOrder() -> FileSortOrder {
        guard let raw = FileManagerPreferences.defaults.string(forKey: sortOrderKey),
              let order = FileSortOrder(rawValue: raw) else {
            return .ascending
        }
        return order
    }

    static func saveSortOrder(_ order: FileSortOrder) {
        FileManagerPreferences.defaults.set(order.rawValue, forKey: sortOrderKey)
    }

    static func loadDensity() -> ListDensity {
        guard let raw = FileManagerPreferences.defaults.string(forKey: densityKey),
              let density = ListDensity(rawValue: raw) else {
            return .list
        }
        return density
    }

    static func saveDensity(_ density: ListDensity) {
        FileManagerPreferences.defaults.set(density.rawValue, forKey: densityKey)
    }

    static func loadShowHiddenFiles() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: hiddenKey)
    }

    static func saveShowHiddenFiles(_ show: Bool) {
        FileManagerPreferences.defaults.set(show, forKey: hiddenKey)
    }

    static func loadShowThumbnails() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: thumbnailsKey)
    }

    static func saveShowThumbnails(_ show: Bool) {
        FileManagerPreferences.defaults.set(show, forKey: thumbnailsKey)
    }

    static func loadDualPaneEnabled() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: dualPaneKey)
    }

    static func saveDualPaneEnabled(_ enabled: Bool) {
        FileManagerPreferences.defaults.set(enabled, forKey: dualPaneKey)
    }

    static func loadSecondaryPaneURL(fallback: URL) -> URL {
        guard let path = FileManagerPreferences.defaults.string(forKey: secondaryPaneURLKey),
              !path.isEmpty else {
            return fallback
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func saveSecondaryPaneURL(_ url: URL) {
        FileManagerPreferences.defaults.set(url.standardizedFileURL.path, forKey: secondaryPaneURLKey)
    }
}

enum FileEntrySorting {
    static func sort(
        _ entries: [FileEntry],
        key: FileSortKey,
        order: FileSortOrder
    ) -> [FileEntry] {
        let ascending = order == .ascending
        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }

            let comparison: ComparisonResult
            switch key {
            case .name:
                comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            case .size:
                let left = lhs.size ?? 0
                let right = rhs.size ?? 0
                if left < right { comparison = .orderedAscending }
                else if left > right { comparison = .orderedDescending }
                else { comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name) }
            case .date:
                if lhs.modified < rhs.modified { comparison = .orderedAscending }
                else if lhs.modified > rhs.modified { comparison = .orderedDescending }
                else { comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name) }
            }

            if comparison == .orderedSame { return false }
            let forward = comparison == .orderedAscending
            return ascending ? forward : !forward
        }
    }
}