import AppKit
import Foundation

public struct FileSelectionState: Equatable {
    public var selectedURLs: Set<URL>
    public var primarySelectedURL: URL?
    public var selectionAnchorURL: URL?

    public init(
        selectedURLs: Set<URL> = [],
        primarySelectedURL: URL? = nil,
        selectionAnchorURL: URL? = nil
    ) {
        self.selectedURLs = selectedURLs
        self.primarySelectedURL = primarySelectedURL
        self.selectionAnchorURL = selectionAnchorURL
    }
}

public enum FileSelectionLogic {
    public static func apply(
        state: FileSelectionState,
        selecting entry: FileEntry,
        displayedEntries: [FileEntry],
        modifiers: NSEvent.ModifierFlags
    ) -> FileSelectionState {
        var state = state
        let url = entry.url.standardizedFileURL
        let items = displayedEntries

        if modifiers.contains(.command) {
            if state.selectedURLs.contains(url) {
                state.selectedURLs.remove(url)
                if state.primarySelectedURL == url {
                    state.primarySelectedURL = items
                        .filter { state.selectedURLs.contains($0.url.standardizedFileURL) }
                        .last?.url.standardizedFileURL
                }
            } else {
                state.selectedURLs.insert(url)
                state.primarySelectedURL = url
            }
            state.selectionAnchorURL = url
        } else if modifiers.contains(.shift),
                  let anchor = state.selectionAnchorURL ?? state.primarySelectedURL,
                  let startIndex = items.firstIndex(where: { $0.url.standardizedFileURL == anchor }),
                  let endIndex = items.firstIndex(where: { $0.url.standardizedFileURL == url }) {
            let range = min(startIndex, endIndex)...max(startIndex, endIndex)
            state.selectedURLs = Set(items[range].map { $0.url.standardizedFileURL })
            state.primarySelectedURL = url
        } else {
            state.selectedURLs = [url]
            state.primarySelectedURL = url
            state.selectionAnchorURL = url
        }

        return state
    }

    public static func selectAll(displayedEntries: [FileEntry]) -> FileSelectionState {
        guard let last = displayedEntries.last else {
            return FileSelectionState()
        }
        return FileSelectionState(
            selectedURLs: Set(displayedEntries.map { $0.url.standardizedFileURL }),
            primarySelectedURL: last.url.standardizedFileURL,
            selectionAnchorURL: last.url.standardizedFileURL
        )
    }

    public static func adjacentIndex(
        displayedEntries: [FileEntry],
        currentPrimary: URL?,
        selectedURLs: Set<URL>,
        offset: Int
    ) -> Int? {
        guard !displayedEntries.isEmpty else { return nil }

        let currentURL = currentPrimary
            ?? displayedEntries.first(where: { selectedURLs.contains($0.url.standardizedFileURL) })?.url.standardizedFileURL

        if let currentURL,
           let currentIndex = displayedEntries.firstIndex(where: { $0.url.standardizedFileURL == currentURL }) {
            return min(max(currentIndex + offset, 0), displayedEntries.count - 1)
        }

        return offset > 0 ? 0 : displayedEntries.count - 1
    }
}