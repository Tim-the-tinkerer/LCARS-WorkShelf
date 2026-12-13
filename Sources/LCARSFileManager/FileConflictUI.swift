import Foundation

enum PendingConflictKind: Equatable {
    case move(sources: [URL], destinationDirectory: URL)
    case paste(
        clipboard: FileClipboardState,
        destinationDirectory: URL,
        keepViewingCurrentDirectory: Bool
    )
    case duplicate(sources: [URL], directory: URL)
    case dragDrop(
        sources: [URL],
        destinationDirectory: URL,
        operation: FileClipboardOperation
    )
}

struct PendingConflict: Equatable {
    let kind: PendingConflictKind
    let message: String
    let returnDialog: BrowserDialog?
}