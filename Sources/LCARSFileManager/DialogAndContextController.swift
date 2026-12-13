import Foundation

/// Dialogs, location-shortcut editor, and context-menu presentation — owned by `FileBrowserModel`.
/// File operations and context-action dispatch stay on the façade.
@MainActor
final class DialogAndContextController: ObservableObject {
    @Published var activeDialog: BrowserDialog?
    @Published var dialogText = ""
    @Published var fileInfoReport: FileInfoReport?
    @Published var activeContextMenu: LCARSContextMenuState?
    @Published var locationShortcuts: [LocationShortcut] = []
    @Published var locationEditorDrafts: [LocationShortcut] = []
    @Published var locationEditorSelectedID: UUID?
    @Published var batchRenameRequest = BatchRename.Request()
    var pendingPinURL: URL?

    func loadShortcuts(home: URL) {
        locationShortcuts = LocationShortcutStore.load(home: home)
    }

    var hasActiveDialog: Bool { activeDialog != nil }

    var selectedLocationEditorDraft: LocationShortcut? {
        guard let id = locationEditorSelectedID else { return nil }
        return locationEditorDrafts.first(where: { $0.id == id })
    }

    func present(_ dialog: BrowserDialog, text: String? = nil) {
        if let text { dialogText = text }
        activeDialog = dialog
    }

    func dismissDialog() {
        activeDialog = nil
        pendingPinURL = nil
        fileInfoReport = nil
    }

    func presentContextMenu(header: String, items: [LCARSContextMenuItem], at windowLocation: CGPoint) {
        activeContextMenu = LCARSContextMenuState(
            header: header.uppercased(),
            items: items,
            windowLocation: windowLocation
        )
    }

    func dismissContextMenu() {
        activeContextMenu = nil
    }

    func beginLocationsEditor(selecting id: UUID? = nil) {
        locationEditorDrafts = locationShortcuts
        locationEditorSelectedID = id ?? locationShortcuts.first?.id
        activeDialog = .editLocations
    }

    func addLocationEditorEntry(label: String, url: URL) {
        let shortcut = LocationShortcut(label: label, url: url)
        locationEditorDrafts.append(shortcut)
        locationEditorSelectedID = shortcut.id
    }

    func removeSelectedLocationEditorEntry() {
        guard let id = locationEditorSelectedID,
              let index = locationEditorDrafts.firstIndex(where: { $0.id == id }) else { return }
        locationEditorDrafts.remove(at: index)
        if locationEditorDrafts.isEmpty {
            locationEditorSelectedID = nil
        } else {
            let nextIndex = min(index, locationEditorDrafts.count - 1)
            locationEditorSelectedID = locationEditorDrafts[nextIndex].id
        }
    }

    func canMoveSelectedLocationEditorEntry(offset: Int) -> Bool {
        guard let id = locationEditorSelectedID,
              let index = locationEditorDrafts.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        return target >= 0 && target < locationEditorDrafts.count
    }

    func moveSelectedLocationEditorEntry(offset: Int) {
        guard canMoveSelectedLocationEditorEntry(offset: offset),
              let id = locationEditorSelectedID,
              let index = locationEditorDrafts.firstIndex(where: { $0.id == id }) else { return }
        locationEditorDrafts.swapAt(index, index + offset)
    }

    func resetLocationsEditorToDefaults(home: URL) {
        locationEditorDrafts = LocationShortcutStore.defaults(home: home)
        locationEditorSelectedID = locationEditorDrafts.first?.id
    }

    enum LocationSaveResult {
        case empty
        case saved(Int)
    }

    func saveLocationsEditor(resolvePath: (String) -> URL?) -> LocationSaveResult {
        let cleaned = locationEditorDrafts.compactMap { draft -> LocationShortcut? in
            let label = draft.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return nil }
            guard let url = resolvePath(draft.path) else { return nil }
            var entry = draft
            entry.label = label
            entry.path = url.standardizedFileURL.path
            return entry
        }

        guard !cleaned.isEmpty else { return .empty }

        locationShortcuts = cleaned
        LocationShortcutStore.save(cleaned)
        clearLocationEditor()
        activeDialog = nil
        return .saved(cleaned.count)
    }

    func cancelLocationsEditor() {
        clearLocationEditor()
        activeDialog = nil
    }

    func clearLocationEditor() {
        locationEditorDrafts = []
        locationEditorSelectedID = nil
    }

    func removeLocationShortcut(_ id: UUID) -> Bool {
        guard locationShortcuts.count > 1 else { return false }
        locationShortcuts.removeAll { $0.id == id }
        LocationShortcutStore.save(locationShortcuts)
        return true
    }

    func beginPinDialog(url: URL, label: String) {
        pendingPinURL = url
        dialogText = label
        activeDialog = .addPin
    }

    func beginBatchRename() {
        batchRenameRequest = BatchRename.Request()
        activeDialog = .batchRename
    }

    func resetBatchRename() {
        batchRenameRequest = BatchRename.Request()
    }

    func presentFileInfo(_ report: FileInfoReport) {
        fileInfoReport = report
        activeDialog = .fileInfo
    }
}
