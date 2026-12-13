import AppKit
import SwiftUI

enum FilePaneID: String, CaseIterable, Identifiable {
    case primary
    case secondary

    var id: String { rawValue }

    var label: String {
        switch self {
        case .primary: return "PRIMARY"
        case .secondary: return "SECONDARY"
        }
    }
}

struct FilePaneData: Equatable {
    var currentURL: URL
    var entries: [FileEntry] = []
    var sortedEntries: [FileEntry] = []
    var displayedEntries: [FileEntry] = []
    var selectedURLs: Set<URL> = []
    var primarySelectedURL: URL?
    var selectionAnchorURL: URL?
    var filterText = ""
    var directoryLoadFailed = false
    var lastDirectoryError = ""
}

private struct FilePaneIDKey: EnvironmentKey {
    static let defaultValue: FilePaneID = .primary
}

extension EnvironmentValues {
    var filePaneID: FilePaneID {
        get { self[FilePaneIDKey.self] }
        set { self[FilePaneIDKey.self] = newValue }
    }
}

extension NSPasteboard.PasteboardType {
    static let lcarsDragSourcePane = NSPasteboard.PasteboardType("com.lcars-file-manager.drag-source-pane")
}

enum FilePaneDragSupport {
    static func writeSourcePane(_ pane: FilePaneID, to pasteboard: NSPasteboard) {
        pasteboard.setString(pane.rawValue, forType: .lcarsDragSourcePane)
    }

    static func readSourcePane(from pasteboard: NSPasteboard) -> FilePaneID? {
        guard let raw = pasteboard.string(forType: .lcarsDragSourcePane),
              let pane = FilePaneID(rawValue: raw) else {
            return nil
        }
        return pane
    }

    @MainActor
    static func sourcePane(from info: NSDraggingInfo) -> FilePaneID? {
        if let pane = readSourcePane(from: info.draggingPasteboard) {
            return pane
        }
        var view: NSView? = info.draggingSource as? NSView
        while let current = view {
            if let table = current as? LCARSFileTableView,
               let pane = table.sourcePaneID {
                return pane
            }
            view = current.superview
        }
        return nil
    }
}