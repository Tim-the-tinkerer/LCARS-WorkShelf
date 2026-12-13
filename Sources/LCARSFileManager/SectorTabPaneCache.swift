import Foundation

/// In-memory snapshot of the primary pane for instant sector-tab switching.
struct SectorTabPaneSnapshot: Equatable {
    var currentURL: URL
    var entries: [FileEntry]
    var selectedURLs: Set<URL>
    var primarySelectedURL: URL?
    var selectionAnchorURL: URL?
    var filterText: String
    var directoryLoadFailed: Bool
    var lastDirectoryError: String
    var includeHiddenFiles: Bool
}

enum SectorTabPaneCache {
    private static var snapshots: [UUID: SectorTabPaneSnapshot] = [:]

    static func snapshot(for tabID: UUID) -> SectorTabPaneSnapshot? {
        snapshots[tabID]
    }

    static func store(_ snapshot: SectorTabPaneSnapshot, for tabID: UUID) {
        snapshots[tabID] = snapshot
    }

    static func remove(tabID: UUID) {
        snapshots.removeValue(forKey: tabID)
    }

    static func invalidateAll() {
        snapshots.removeAll(keepingCapacity: true)
    }

    static func isValid(
        _ snapshot: SectorTabPaneSnapshot,
        for tab: FileSectorTab,
        includeHiddenFiles: Bool
    ) -> Bool {
        snapshot.currentURL.standardizedFileURL.path == tab.currentURLPath
            && snapshot.includeHiddenFiles == includeHiddenFiles
            && !snapshot.directoryLoadFailed
    }
}