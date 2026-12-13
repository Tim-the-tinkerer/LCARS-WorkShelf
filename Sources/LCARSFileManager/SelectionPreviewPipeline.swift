import AppKit
import Foundation

/// Façade hooks for selection-driven auto-preview. Selection state lives on
/// `NavigationAndSectorTabCoordinator`; debounce on `PreviewContentCoordinator`;
/// actual `preview(_:)` / Quick Look / status stay on `FileBrowserModel`.
struct SelectionPreviewCallbacks {
    var isPreviewPinned: () -> Bool
    var showingPreview: () -> Bool
    var activatePane: (FilePaneID) -> Void
    var updateSelectionStatus: (FileEntry, FilePaneID) -> Void
    var syncQuickLook: () -> Void
    var stopPreviewPlayback: () -> Void
    var loadPreview: (FileEntry) -> Void
    var stillCurrent: (URL) -> FileEntry?
}

@MainActor
enum SelectionPreviewPipeline {
    static func select(
        _ entry: FileEntry,
        modifiers: NSEvent.ModifierFlags,
        pane: FilePaneID?,
        navigation: NavigationAndSectorTabCoordinator,
        preview: PreviewContentCoordinator,
        callbacks: SelectionPreviewCallbacks
    ) {
        let targetPane = pane ?? navigation.activePane
        callbacks.activatePane(targetPane)
        let previousURL = navigation.applyClickSelection(entry, modifiers: modifiers, pane: targetPane)
        updatePreviewForPrimarySelection(
            previousURL: previousURL,
            pane: targetPane,
            navigation: navigation,
            preview: preview,
            callbacks: callbacks
        )
        callbacks.updateSelectionStatus(entry, targetPane)
        callbacks.syncQuickLook()
    }

    static func updatePreviewForPrimarySelection(
        previousURL: URL?,
        pane: FilePaneID,
        navigation: NavigationAndSectorTabCoordinator,
        preview: PreviewContentCoordinator,
        callbacks: SelectionPreviewCallbacks
    ) {
        let entry = navigation.selectedEntry(for: pane)
        let decision = SelectionPreviewPolicy.decide(
            isActivePane: pane == navigation.activePane,
            isPinned: callbacks.isPreviewPinned(),
            entry: entry,
            previousURL: previousURL,
            showingPreview: callbacks.showingPreview(),
            canPreview: entry.map { PreviewLoader.canPreview($0.url) } ?? false
        )

        switch decision {
        case .ignore:
            break
        case .stop:
            preview.cancelPendingPreview()
            callbacks.stopPreviewPlayback()
        case .schedule:
            guard let entry else { return }
            schedulePreview(
                entry,
                immediate: false,
                preview: preview,
                callbacks: callbacks
            )
        }
    }

    static func schedulePreview(
        _ entry: FileEntry,
        immediate: Bool,
        preview: PreviewContentCoordinator,
        callbacks: SelectionPreviewCallbacks
    ) {
        preview.schedulePreview(
            entry,
            immediate: immediate,
            stillCurrent: callbacks.stillCurrent,
            load: callbacks.loadPreview
        )
    }
}
