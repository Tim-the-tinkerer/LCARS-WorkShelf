import Foundation

/// In-memory snapshot of the secondary pane for instant dual-pane restore.
enum SecondaryPaneCache {
    private static var snapshot: SectorTabPaneSnapshot?

    static func storedSnapshot() -> SectorTabPaneSnapshot? {
        snapshot
    }

    static func store(_ snapshot: SectorTabPaneSnapshot) {
        self.snapshot = snapshot
    }

    static func invalidate() {
        snapshot = nil
    }

    static func isValid(_ snapshot: SectorTabPaneSnapshot, includeHiddenFiles: Bool) -> Bool {
        snapshot.includeHiddenFiles == includeHiddenFiles && !snapshot.directoryLoadFailed
    }
}