import AppKit
import Foundation

/// Remembers first-visible row / clip-view origin so remounting a file table
/// (e.g. after live window resize) can restore scroll position.
@MainActor
enum FileListScrollMemory {
    private struct Anchor {
        var firstVisibleRow: Int
        var documentOriginY: CGFloat
        var entryCount: Int
    }

    private static var anchors: [FilePaneID: Anchor] = [:]

    static func capture(pane: FilePaneID, tableView: NSTableView, scrollView: NSScrollView) {
        let visible = tableView.rows(in: tableView.visibleRect)
        let row = max(0, visible.location)
        anchors[pane] = Anchor(
            firstVisibleRow: row,
            documentOriginY: scrollView.contentView.bounds.origin.y,
            entryCount: tableView.numberOfRows
        )
    }

    static func restore(pane: FilePaneID, tableView: NSTableView, scrollView: NSScrollView) {
        guard let anchor = anchors[pane], tableView.numberOfRows > 0 else { return }

        // Prefer document origin when the listing size is unchanged (typical after resize remount).
        if anchor.entryCount == tableView.numberOfRows {
            let documentHeight = scrollView.documentView?.bounds.height ?? 0
            let clipHeight = scrollView.contentView.bounds.height
            let maxY = max(0, documentHeight - clipHeight)
            let y = min(max(0, anchor.documentOriginY), maxY)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return
        }

        let row = min(anchor.firstVisibleRow, tableView.numberOfRows - 1)
        tableView.scrollRowToVisible(row)
    }

    /// Call before live-resize unmounts the main chrome so every visible table can stash offset.
    static func captureAllVisibleTables(in root: NSView?) {
        guard let root else { return }
        captureTables(in: root)
    }

    private static func captureTables(in view: NSView) {
        if let scroll = view as? LCARSFileScrollView,
           let table = scroll.documentView as? LCARSFileTableView,
           let pane = table.sourcePaneID {
            capture(pane: pane, tableView: table, scrollView: scroll)
        }
        for child in view.subviews {
            captureTables(in: child)
        }
    }
}
