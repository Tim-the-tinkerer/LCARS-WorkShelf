import LCARSControls
import AppKit
import Foundation
import UniformTypeIdentifiers

enum BrowserDialog: Identifiable {
    case newFolder
    case rename
    case delete
    case addPin
    case fileInfo
    case enterpriseSchematic
    case engineeringDisplay
    case help
    case moveTo
    case conflictResolve
    case batchRename
    case emptyTrash
    case editLocations
    case replacementStashRecovery

    var id: Self { self }
}

@MainActor
final class FileBrowserModel: ObservableObject {
    /// Panes, sector tabs, path editing, listing cache.
    let navigation: NavigationAndSectorTabCoordinator
    /// Clipboard, conflicts, undo, live transfer session.
    let transfers = TransferAndUndoCoordinator()
    /// Non-media preview payload (images / documents / archives).
    let preview = PreviewContentCoordinator()
    /// Alert posture, sound/voice, list density.
    let interfaceSettings = AlertAndInterfaceSettingsController()
    /// Engineering / schematic detach sessions.
    let detachedWindows = DetachedWindowCoordinator()
    /// Dialogs, location editor, context-menu presentation.
    let dialogs = DialogAndContextController()
    /// Sidebar pins, recents, and starred items.
    let collections = SidebarCollectionsController()
    /// High-frequency system telemetry (engineering display polls).
    let telemetry = EngineeringTelemetryStore()
    /// Media queue + playback session.
    let media = MediaSessionStore()
    /// 1 Hz stardate clock.
    let chronometer = ChronometerStore()

    @Published var statusMessage = "AWAITING INPUT"
    @Published private(set) var operationsLog: [OperationsLogEntry] = []
    @Published var isProcessing = false
    @Published var showingTerminal = false
    @Published private(set) var terminalSyncToken = 0

    let rootURL: URL
    let trashURL: URL
    @Published private(set) var trashItemCount = 0

    private let fileManager = FileManager.default

    // MARK: - Façade shims (same public API; state lives on coordinators)

    var activeDialog: BrowserDialog? {
        get { dialogs.activeDialog }
        set { dialogs.activeDialog = newValue }
    }
    var dialogText: String {
        get { dialogs.dialogText }
        set { dialogs.dialogText = newValue }
    }
    var fileInfoReport: FileInfoReport? {
        get { dialogs.fileInfoReport }
        set { dialogs.fileInfoReport = newValue }
    }
    var activeContextMenu: LCARSContextMenuState? {
        get { dialogs.activeContextMenu }
        set { dialogs.activeContextMenu = newValue }
    }
    var locationShortcuts: [LocationShortcut] {
        get { dialogs.locationShortcuts }
        set { dialogs.locationShortcuts = newValue }
    }
    var locationEditorDrafts: [LocationShortcut] {
        get { dialogs.locationEditorDrafts }
        set { dialogs.locationEditorDrafts = newValue }
    }
    var locationEditorSelectedID: UUID? {
        get { dialogs.locationEditorSelectedID }
        set { dialogs.locationEditorSelectedID = newValue }
    }
    var batchRenameRequest: BatchRename.Request {
        get { dialogs.batchRenameRequest }
        set { dialogs.batchRenameRequest = newValue }
    }
    private var pendingPinURL: URL? {
        get { dialogs.pendingPinURL }
        set { dialogs.pendingPinURL = newValue }
    }
    var pinnedDirectories: [PinnedDirectory] {
        get { collections.pinnedDirectories }
        set { collections.pinnedDirectories = newValue }
    }
    var recentFolders: [RecentFolder] {
        get { collections.recentFolders }
        set { collections.recentFolders = newValue }
    }
    var starredItems: [StarredItem] {
        get { collections.starredItems }
        set { collections.starredItems = newValue }
    }

    var currentURL: URL {
        get { navigation.currentURL }
        set { navigation.currentURL = newValue }
    }
    var entries: [FileEntry] {
        get { navigation.entries }
        set { navigation.entries = newValue }
    }
    var selectedURLs: Set<URL> {
        get { navigation.selectedURLs }
        set { navigation.selectedURLs = newValue }
    }
    var primarySelectedURL: URL? {
        get { navigation.primarySelectedURL }
        set { navigation.primarySelectedURL = newValue }
    }
    private var selectionAnchorURL: URL? {
        get { navigation.selectionAnchorURL }
        set { navigation.selectionAnchorURL = newValue }
    }
    var filterText: String {
        get { navigation.filterText }
        set { navigation.filterText = newValue }
    }
    var primaryDirectoryLoading: Bool {
        get { navigation.primaryDirectoryLoading }
        set { navigation.primaryDirectoryLoading = newValue }
    }
    var secondaryDirectoryLoading: Bool {
        get { navigation.secondaryDirectoryLoading }
        set { navigation.secondaryDirectoryLoading = newValue }
    }
    var directoryLoadFailed: Bool {
        get { navigation.directoryLoadFailed }
        set { navigation.directoryLoadFailed = newValue }
    }
    var lastDirectoryError: String {
        get { navigation.lastDirectoryError }
        set { navigation.lastDirectoryError = newValue }
    }
    var alertMode: LCARSAlertMode {
        get { interfaceSettings.alertMode }
        set { interfaceSettings.alertMode = newValue }
    }
    var alertPosture: LCARSAlertPosture {
        get { interfaceSettings.alertPosture }
        set { interfaceSettings.alertPosture = newValue }
    }
    private var transientAlertMode: LCARSAlertMode {
        get { interfaceSettings.transientAlertMode }
        set { interfaceSettings.transientAlertMode = newValue }
    }
    var soundEnabled: Bool {
        get { interfaceSettings.soundEnabled }
        set { interfaceSettings.soundEnabled = newValue }
    }
    var voiceEnabled: Bool {
        get { interfaceSettings.voiceEnabled }
        set { interfaceSettings.voiceEnabled = newValue }
    }
    var showingPreview: Bool {
        get { preview.showingPreview }
        set { preview.showingPreview = newValue }
    }
    var engineeringDisplayDetached: Bool {
        get { detachedWindows.engineeringDisplayDetached }
        set { detachedWindows.engineeringDisplayDetached = newValue }
    }
    var engineeringDisplayDetachToken: Int {
        get { detachedWindows.engineeringDisplayDetachToken }
        set { detachedWindows.engineeringDisplayDetachToken = newValue }
    }
    var engineeringDisplayTab: EngineeringDisplayTab {
        get { detachedWindows.engineeringDisplayTab }
        set { detachedWindows.engineeringDisplayTab = newValue }
    }
    var enterpriseSchematicDetached: Bool {
        get { detachedWindows.enterpriseSchematicDetached }
        set { detachedWindows.enterpriseSchematicDetached = newValue }
    }
    var enterpriseSchematicDetachToken: Int {
        get { detachedWindows.enterpriseSchematicDetachToken }
        set { detachedWindows.enterpriseSchematicDetachToken = newValue }
    }
    var previewTitle: String {
        get { preview.previewTitle }
        set { preview.previewTitle = newValue }
    }
    var previewContent: String {
        get { preview.previewContent }
        set { preview.previewContent = newValue }
    }
    var previewImage: NSImage? {
        get { preview.previewImage }
        set { preview.previewImage = newValue }
    }
    var previewNote: String {
        get { preview.previewNote }
        set { preview.previewNote = newValue }
    }
    var previewImageIndex: Int? {
        get { preview.previewImageIndex }
        set { preview.previewImageIndex = newValue }
    }
    var previewDocumentURL: URL? {
        get { preview.previewDocumentURL }
        set { preview.previewDocumentURL = newValue }
    }
    var previewDocumentKind: PreviewDocumentKind? {
        get { preview.previewDocumentKind }
        set { preview.previewDocumentKind = newValue }
    }
    var previewAttributedText: NSAttributedString? {
        get { preview.previewAttributedText }
        set { preview.previewAttributedText = newValue }
    }
    var previewArchiveURL: URL? {
        get { preview.previewArchiveURL }
        set { preview.previewArchiveURL = newValue }
    }
    var previewArchiveListing: ArchivePreviewResult? {
        get { preview.previewArchiveListing }
        set { preview.previewArchiveListing = newValue }
    }
    var pendingReplacementStashes: [URL] {
        get { transfers.pendingReplacementStashes }
        set { transfers.pendingReplacementStashes = newValue }
    }
    var fileClipboard: FileClipboardState? {
        get { transfers.fileClipboard }
        set { transfers.fileClipboard = newValue }
    }
    var movePickerURL: URL {
        get { transfers.movePickerURL }
        set { transfers.movePickerURL = newValue }
    }
    var movePickerEntries: [FileEntry] {
        get { transfers.movePickerEntries }
        set { transfers.movePickerEntries = newValue }
    }
    var movePickerSourceName: String {
        get { transfers.movePickerSourceName }
        set { transfers.movePickerSourceName = newValue }
    }
    var movePickerSourceURLs: [URL] {
        get { transfers.movePickerSourceURLs }
        set { transfers.movePickerSourceURLs = newValue }
    }
    var movePickerFilterText: String {
        get { transfers.movePickerFilterText }
        set { transfers.movePickerFilterText = newValue }
    }
    var pendingConflict: PendingConflict? {
        get { transfers.pendingConflict }
        set { transfers.pendingConflict = newValue }
    }
    var undoStack: LCARSUndoStack { transfers.undoStack }
    var sortKey: FileSortKey {
        get { navigation.sortKey }
        set { navigation.sortKey = newValue }
    }
    var sortOrder: FileSortOrder {
        get { navigation.sortOrder }
        set { navigation.sortOrder = newValue }
    }
    var listDensity: ListDensity {
        get { interfaceSettings.listDensity }
        set { interfaceSettings.listDensity = newValue }
    }
    var showHiddenFiles: Bool {
        get { navigation.showHiddenFiles }
        set { navigation.showHiddenFiles = newValue }
    }
    var showThumbnails: Bool {
        get { navigation.showThumbnails }
        set { navigation.showThumbnails = newValue }
    }
    var dualPaneEnabled: Bool {
        get { navigation.dualPaneEnabled }
        set { navigation.dualPaneEnabled = newValue }
    }
    var activePane: FilePaneID {
        get { navigation.activePane }
        set { navigation.activePane = newValue }
    }
    var secondaryPane: FilePaneData {
        get { navigation.secondaryPane }
        set { navigation.secondaryPane = newValue }
    }
    var transferStatusLine: String {
        get { transfers.transferStatusLine }
        set { transfers.transferStatusLine = newValue }
    }
    var transferProgress: TransferProgress? {
        get { transfers.transferProgress }
        set { transfers.transferProgress = newValue }
    }
    var sectorTabs: [FileSectorTab] {
        get { navigation.sectorTabs }
        set { navigation.sectorTabs = newValue }
    }
    var activeSectorTabID: UUID {
        get { navigation.activeSectorTabID }
        set { navigation.activeSectorTabID = newValue }
    }
    var isEditingPath: Bool {
        get { navigation.isEditingPath }
        set { navigation.isEditingPath = newValue }
    }
    var pathEditText: String {
        get { navigation.pathEditText }
        set { navigation.pathEditText = newValue }
    }
    private var directoryLoadTask: Task<Void, Never>? {
        get { navigation.directoryLoadTask }
        set { navigation.directoryLoadTask = newValue }
    }
    private var secondaryDirectoryLoadTask: Task<Void, Never>? {
        get { navigation.secondaryDirectoryLoadTask }
        set { navigation.secondaryDirectoryLoadTask = newValue }
    }
    private var primaryDirectoryLoadGeneration: UInt64 {
        get { navigation.primaryDirectoryLoadGeneration }
        set { navigation.primaryDirectoryLoadGeneration = newValue }
    }
    private var secondaryDirectoryLoadGeneration: UInt64 {
        get { navigation.secondaryDirectoryLoadGeneration }
        set { navigation.secondaryDirectoryLoadGeneration = newValue }
    }
    private var dragSourcePane: FilePaneID? {
        get { transfers.dragSourcePane }
        set { transfers.dragSourcePane = newValue }
    }
    private var recentDropSignature: String? {
        get { transfers.recentDropSignature }
        set { transfers.recentDropSignature = newValue }
    }
    private var recentDropTime: Date? {
        get { transfers.recentDropTime }
        set { transfers.recentDropTime = newValue }
    }
    private var movePickerLoadTask: Task<Void, Never>? {
        get { transfers.movePickerLoadTask }
        set { transfers.movePickerLoadTask = newValue }
    }
    private var sortGenerationPrimary: UInt64 {
        get { navigation.sortGenerationPrimary }
        set { navigation.sortGenerationPrimary = newValue }
    }
    private var sortGenerationSecondary: UInt64 {
        get { navigation.sortGenerationSecondary }
        set { navigation.sortGenerationSecondary = newValue }
    }
    var sortedEntries: [FileEntry] {
        get { navigation.sortedEntries }
        set { navigation.sortedEntries = newValue }
    }
    var primaryDisplayedEntries: [FileEntry] {
        get { navigation.primaryDisplayedEntries }
        set { navigation.primaryDisplayedEntries = newValue }
    }
    private var directoryRescanDebounceTasks: [FilePaneID: Task<Void, Never>] {
        get { navigation.directoryRescanDebounceTasks }
        set { navigation.directoryRescanDebounceTasks = newValue }
    }
    private var pendingDirectoryRescans: [FilePaneID: PendingDirectoryLoad] {
        get { navigation.pendingDirectoryRescans }
        set { navigation.pendingDirectoryRescans = newValue }
    }
    private var filterRebuildTasks: [FilePaneID: Task<Void, Never>] {
        get { navigation.filterRebuildTasks }
        set { navigation.filterRebuildTasks = newValue }
    }
    private var filterRebuildGenerations: [FilePaneID: UInt64] {
        get { navigation.filterRebuildGenerations }
        set { navigation.filterRebuildGenerations = newValue }
    }

    var isTransferInProgress: Bool { transfers.isTransferInProgress }

    var canCancelTransfer: Bool { transfers.canCancelTransfer }

    func cancelActiveTransfer() {
        guard transfers.requestCancel() else { return }
        setStatus("CANCELLING TRANSFER...", processing: true)
    }



    init() {
        FilePresentationCache.configure()
        // Warm klaxon + tone engine so red alert / stand-down are not disk-bound.
        LCARSSoundPlayer.shared.preload()

        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let home = fileManager.homeDirectoryForCurrentUser
        let trash = fileManager.urls(for: .trashDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent(".Trash", isDirectory: true)
        rootURL = root
        trashURL = trash.standardizedFileURL
        navigation = NavigationAndSectorTabCoordinator(
            rootURL: root,
            trashURL: trash.standardizedFileURL,
            home: home
        )

        dialogs.loadShortcuts(home: home)
        collections.load()
        refreshTrashItemCount()
        let activeTab = navigation.activeSectorTab
        loadDirectory(
            at: activeTab.currentURL,
            restoreSelection: activeTab.selectedURLs(),
            focusURL: activeTab.primarySelectedURL()
        )
        if dualPaneEnabled {
            if !restoreSecondaryPaneFromCache() {
                loadDirectory(at: secondaryPane.currentURL, pane: .secondary)
            }
        }

        audioPlayer.onPlaybackEnded = { [weak self] in
            self?.advanceMediaQueueIfNeeded()
        }

        Task { @MainActor in
            pipelineCapabilities = MediaPipelineDiagnostics.capabilityMatrix()
        }

        presentReplacementStashRecoveryIfNeeded()
    }

    /// Offer recovery for `.lcars-replaced-*` files left after quit/crash without undo.
    private func presentReplacementStashRecoveryIfNeeded() {
        let orphans = ReplacementStashRegistry.loadExisting(fileManager: fileManager)
        guard !orphans.isEmpty else { return }
        pendingReplacementStashes = orphans
        activeDialog = .replacementStashRecovery
        setStatus("RECOVERY — \(orphans.count) REPLACED ITEM(S) FOUND")
    }

    var replacementStashRecoveryMessage: String {
        let count = pendingReplacementStashes.count
        guard count > 0 else {
            return "NO ORPHANED REPLACEMENT STASHES."
        }
        let sample = pendingReplacementStashes.prefix(3).map { url in
            let original = ReplacementStash.originalFileName(from: url.lastPathComponent) ?? url.lastPathComponent
            return "\(url.deletingLastPathComponent().lastPathComponent)/\(original)"
        }.joined(separator: ", ")
        let more = count > 3 ? "…" : ""
        return "FOUND \(count) DISPLACED FILE(S) FROM AN INTERRUPTED REPLACE (\(sample)\(more)). RESTORE THEM TO THEIR ORIGINAL NAMES, OR DISCARD THE HIDDEN STASHES."
    }

    func restorePendingReplacementStashes() {
        let stashes = pendingReplacementStashes
        var restored = 0
        var failed = 0
        for stash in stashes {
            guard let original = ReplacementStash.originalURL(for: stash) else {
                failed += 1
                continue
            }
            do {
                if fileManager.fileExists(atPath: original.path) {
                    let unique = FileOperations.uniqueCopyDestination(
                        for: original,
                        in: original.deletingLastPathComponent(),
                        fileManager: fileManager
                    )
                    try fileManager.moveItem(at: stash, to: unique)
                } else {
                    try fileManager.moveItem(at: stash, to: original)
                }
                // Unregister only after the stash path is gone.
                if ReplacementStashRegistry.removeIfAbsent(stash, fileManager: fileManager) {
                    restored += 1
                } else {
                    failed += 1
                }
            } catch {
                failed += 1
            }
        }
        pendingReplacementStashes = ReplacementStashRegistry.loadExisting(fileManager: fileManager)
        activeDialog = nil
        rescanDirectory()
        if failed > 0 {
            setStatus("RESTORED \(restored) STASH(ES); \(failed) FAILED")
        } else {
            setStatus("RESTORED \(restored) REPLACED ITEM(S)")
        }
    }

    func discardPendingReplacementStashes() {
        let stashes = pendingReplacementStashes
        var discarded = 0
        for stash in stashes {
            // Only drop the registry entry when the file is confirmed gone.
            if ReplacementStashRegistry.deleteAndUnregister(stash, fileManager: fileManager) {
                discarded += 1
            }
        }
        pendingReplacementStashes = ReplacementStashRegistry.loadExisting(fileManager: fileManager)
        activeDialog = nil
        rescanDirectory()
        setStatus("DISCARDED \(discarded) REPLACEMENT STASH(ES)")
    }

    var isViewingTrash: Bool {
        isViewingTrash(in: activePane)
    }

    var canEmptyTrash: Bool { trashItemCount > 0 }

    var terminalPathLabel: String {
        if isViewingTrash(in: activePane) { return "/ TRASH" }
        let path = paneCurrentURL(activePane).standardizedFileURL.path
        return path.isEmpty ? "/" : path
    }

    var pathDisplay: String {
        pathDisplay(for: activePane)
    }

    var pathInputValue: String {
        if isViewingTrash(in: activePane) { return "/ TRASH" }
        return paneCurrentURL(activePane).standardizedFileURL.path
    }

    var displayedEntries: [FileEntry] {
        displayedEntries(for: activePane)
    }

    var listEmptyState: LCARSEmptyStateKind {
        listEmptyState(for: activePane)
    }

    func applySort(key: FileSortKey) {
        navigation.applySort(key: key)
    }

    func toggleSortOrder() {
        navigation.toggleSortOrder()
    }

    func setListDensity(_ density: ListDensity) {
        interfaceSettings.setListDensity(density)
    }

    func toggleShowHiddenFiles() {
        setShowHiddenFiles(!showHiddenFiles)
    }

    func setShowHiddenFiles(_ show: Bool) {
        guard showHiddenFiles != show else { return }
        navigation.applyShowHiddenFiles(show)
        DirectoryListingCache.invalidateAll()
        SectorTabPaneCache.invalidateAll()
        SecondaryPaneCache.invalidate()
        rescanDirectory(pane: .primary)
        if dualPaneEnabled {
            rescanDirectory(pane: .secondary)
        }
    }

    func toggleShowThumbnails() {
        setShowThumbnails(!showThumbnails)
    }

    func setShowThumbnails(_ show: Bool) {
        guard showThumbnails != show else { return }
        navigation.applyShowThumbnails(show)
        if show {
            // Rebuild rich thumbnails for the new session; keep workspace icons warm.
            FileThumbnailLoader.clearCache()
            FileThumbnailLoader.configureCaches()
        }
    }

    func toggleDualPane() {
        setDualPaneEnabled(!dualPaneEnabled)
    }

    func setDualPaneEnabled(_ enabled: Bool) {
        guard dualPaneEnabled != enabled else { return }
        if !enabled {
            captureSecondaryPaneState()
        }
        navigation.applyDualPaneEnabled(enabled)
        transferStatusLine = ""
        if enabled {
            if restoreSecondaryPaneFromCache() {
                return
            }
            if secondaryPane.entries.isEmpty || secondaryPane.directoryLoadFailed {
                loadDirectory(at: secondaryPane.currentURL, pane: .secondary, rescan: true)
            }
        }
    }

    var canAddSectorTab: Bool { navigation.canAddSectorTab }

    func selectSectorTab(_ id: UUID) {
        guard id != activeSectorTabID, sectorTabs.contains(where: { $0.id == id }) else { return }
        playInterfaceTap()
        captureActiveSectorTabState()
        activeSectorTabID = id
        setActivePane(.primary)
        applySectorTabToPrimary(id)
        persistSectorTabs()
    }

    func newSectorTab(at url: URL? = nil) {
        guard canAddSectorTab else {
            setStatus("SECTOR STACK FULL — MAX \(SectorTabStore.maxTabs) TABS")
            return
        }
        playInterfaceTap()
        captureActiveSectorTabState()
        let target = (url ?? currentURL).standardizedFileURL
        guard isAccessiblePath(target) else {
            setStatus("ACCESS DENIED — INVALID PATH")
            return
        }
        let tab = FileSectorTab.make(for: target, trashURL: trashURL)
        sectorTabs.append(tab)
        activeSectorTabID = tab.id
        setActivePane(.primary)
        applySectorTabToPrimary(tab.id)
        persistSectorTabs()
        setStatus("NEW SECTOR TAB — \(tab.title)")
    }

    func openSectorTab(at url: URL) {
        let path = url.standardizedFileURL.path
        if let existing = sectorTabs.first(where: { $0.currentURLPath == path }) {
            selectSectorTab(existing.id)
            return
        }
        newSectorTab(at: url)
    }

    func closeSectorTab(_ id: UUID) {
        guard sectorTabs.count > 1 else {
            setStatus("SECTOR STACK — KEEP AT LEAST ONE TAB")
            return
        }
        guard let index = sectorTabs.firstIndex(where: { $0.id == id }) else { return }
        playInterfaceTap()
        SectorTabPaneCache.remove(tabID: id)
        if id == activeSectorTabID {
            captureActiveSectorTabState()
            sectorTabs.remove(at: index)
            let neighborIndex = min(index, sectorTabs.count - 1)
            activeSectorTabID = sectorTabs[neighborIndex].id
            applySectorTabToPrimary(activeSectorTabID)
        } else {
            sectorTabs.remove(at: index)
        }
        persistSectorTabs()
        setStatus("SECTOR TAB CLOSED")
    }

    func closeActiveSectorTab() {
        closeSectorTab(activeSectorTabID)
    }

    func selectAdjacentSectorTab(offset: Int) {
        guard let index = sectorTabs.firstIndex(where: { $0.id == activeSectorTabID }) else { return }
        let next = index + offset
        guard sectorTabs.indices.contains(next) else { return }
        selectSectorTab(sectorTabs[next].id)
    }

    func showSectorTabContextMenu(for tab: FileSectorTab, at windowLocation: CGPoint) {
        presentAssembled(
            ContextMenuAssembler.sectorTabMenu(
                id: tab.id,
                title: tab.title,
                canAdd: canAddSectorTab,
                canClose: sectorTabs.count > 1
            ),
            at: windowLocation
        )
    }

    private func captureActiveSectorTabState() {
        navigation.captureActiveSectorTabState()
    }

    private func capturePrimaryPaneSnapshot() -> SectorTabPaneSnapshot {
        navigation.capturePrimaryPaneSnapshot()
    }

    private func captureSecondaryPaneSnapshot() -> SectorTabPaneSnapshot {
        navigation.captureSecondaryPaneSnapshot()
    }

    private func captureSecondaryPaneState() {
        navigation.captureSecondaryPaneState()
    }

    @discardableResult
    private func restoreSecondaryPaneFromCache() -> Bool {
        let restored = navigation.restoreSecondaryPaneFromCache()
        if restored, activePane == .secondary, !showingPreview {
            setStatus("SECONDARY RESTORED — \(secondaryPane.entries.count) ENTRIES")
        }
        return restored
    }

    private func restoreSecondaryPaneFromSnapshot(_ snapshot: SectorTabPaneSnapshot) {
        navigation.restoreSecondaryPaneFromSnapshot(snapshot)
        if activePane == .secondary, !showingPreview {
            setStatus("SECONDARY RESTORED — \(snapshot.entries.count) ENTRIES")
        }
    }

    private func applySectorTabToPrimary(_ id: UUID) {
        guard let tab = sectorTabs.first(where: { $0.id == id }) else { return }
        if let snapshot = SectorTabPaneCache.snapshot(for: id),
           SectorTabPaneCache.isValid(snapshot, for: tab, includeHiddenFiles: showHiddenFiles) {
            restorePrimaryPaneFromSnapshot(snapshot, tab: tab)
            return
        }
        filterText = tab.filterText
        cancelPathEditing()
        loadDirectory(
            at: tab.currentURL,
            pane: .primary,
            restoreSelection: tab.selectedURLs(),
            focusURL: tab.primarySelectedURL()
        )
    }

    private func restorePrimaryPaneFromSnapshot(_ snapshot: SectorTabPaneSnapshot, tab: FileSectorTab) {
        filterText = snapshot.filterText
        cancelPathEditing()
        directoryLoadFailed = snapshot.directoryLoadFailed
        lastDirectoryError = snapshot.lastDirectoryError
        currentURL = snapshot.currentURL
        entries = snapshot.entries
        rebuildSortedEntries(for: .primary)
        selectedURLs = snapshot.selectedURLs
        primarySelectedURL = snapshot.primarySelectedURL
        selectionAnchorURL = snapshot.selectionAnchorURL
        syncQuickLookToSelection()
        if let entry = selectedEntry(for: .primary) {
            updateSelectionStatus(focused: entry, pane: .primary)
            updatePreviewForPrimarySelection(previousURL: nil, pane: .primary)
        } else {
            stopPreviewPlayback()
        }
        if !showingPreview {
            setStatus("SECTOR RESTORED — \(tab.title) — \(snapshot.entries.count) ENTRIES")
        }
    }

    private func persistSectorTabs() {
        navigation.persistSectorTabs()
    }

    func setActivePane(_ pane: FilePaneID) {
        guard activePane != pane else { return }
        activePane = pane
        cancelPathEditing()
        syncQuickLookToSelection()
        if let entry = selectedEntry(for: pane) {
            updateSelectionStatus(focused: entry, pane: pane)
            if pane == activePane {
                updatePreviewForPrimarySelection(previousURL: nil, pane: pane)
            }
        } else {
            stopPreviewPlayback()
        }
    }

    func isPaneDirectoryLoading(_ pane: FilePaneID) -> Bool {
        navigation.isPaneDirectoryLoading(pane)
    }

    func paneCurrentURL(_ pane: FilePaneID) -> URL {
        navigation.paneCurrentURL(pane)
    }

    func paneEntries(_ pane: FilePaneID) -> [FileEntry] {
        navigation.paneEntries(pane)
    }

    func paneSortedEntries(_ pane: FilePaneID) -> [FileEntry] {
        navigation.paneSortedEntries(pane)
    }

    func paneFilterText(_ pane: FilePaneID) -> String {
        navigation.paneFilterText(pane)
    }

    func setPaneFilterText(_ text: String, pane: FilePaneID) {
        navigation.setPaneFilterText(text, pane: pane)
    }

    func displayedEntries(for pane: FilePaneID) -> [FileEntry] {
        navigation.displayedEntries(for: pane)
    }

    func paneSelectedURLs(_ pane: FilePaneID) -> Set<URL> {
        navigation.paneSelectedURLs(pane)
    }

    func panePrimarySelectedURL(_ pane: FilePaneID) -> URL? {
        navigation.panePrimarySelectedURL(pane)
    }

    func isViewingTrash(in pane: FilePaneID) -> Bool {
        navigation.isViewingTrash(in: pane)
    }

    func canGoUp(in pane: FilePaneID) -> Bool {
        navigation.canGoUp(in: pane)
    }

    func pathDisplay(for pane: FilePaneID) -> String {
        navigation.pathDisplay(for: pane)
    }

    func listEmptyState(for pane: FilePaneID) -> LCARSEmptyStateKind {
        navigation.listEmptyState(for: pane)
    }

    func selectedEntries(for pane: FilePaneID) -> [FileEntry] {
        navigation.selectedEntries(for: pane)
    }

    func selectedEntry(for pane: FilePaneID) -> FileEntry? {
        navigation.selectedEntry(for: pane)
    }

    func isSelected(_ entry: FileEntry, in pane: FilePaneID) -> Bool {
        navigation.isSelected(entry, in: pane)
    }

    private func nextSortGeneration(for pane: FilePaneID) -> UInt64 {
        navigation.nextSortGeneration(for: pane)
    }

    private func currentSortGeneration(for pane: FilePaneID) -> UInt64 {
        navigation.currentSortGeneration(for: pane)
    }

    private func applySortedEntries(_ sorted: [FileEntry], pane: FilePaneID) {
        navigation.applySortedEntries(sorted, pane: pane)
    }

    /// Sorts directory entries; large lists run in `Task.detached` so the UI stays responsive.
    private func rebuildSortedEntries(for pane: FilePaneID) {
        navigation.rebuildSortedEntries(for: pane)
    }

    private func rebuildAllSortedEntries() {
        navigation.rebuildAllSortedEntries()
    }

    private func scheduleDisplayedEntriesRebuild(for pane: FilePaneID) {
        navigation.scheduleDisplayedEntriesRebuild(for: pane)
    }

    private func rebuildDisplayedEntries(for pane: FilePaneID) {
        navigation.rebuildDisplayedEntries(for: pane)
    }

    private func applyDisplayedEntries(_ displayed: [FileEntry], pane: FilePaneID) {
        navigation.applyDisplayedEntries(displayed, pane: pane)
    }

    private func mutateSecondary(_ update: (inout FilePaneData) -> Void) {
        navigation.mutateSecondary(update)
    }

    private func recordTransferStatus(
        from sourcePane: FilePaneID?,
        to destinationPane: FilePaneID,
        count: Int,
        verb: String
    ) {
        guard dualPaneEnabled, let sourcePane, sourcePane != destinationPane else {
            transferStatusLine = ""
            return
        }
        transferStatusLine = "\(verb) — \(sourcePane.label) → \(destinationPane.label) — \(count) ITEM(S)"
    }

    private func paneForDirectory(_ url: URL) -> FilePaneID? {
        navigation.paneForDirectory(url)
    }

    private func rescanPanesAfterTransfer(
        sources: Set<URL>,
        sourcePane: FilePaneID?,
        destinationPane: FilePaneID
    ) {
        guard !sources.isEmpty else { return }

        var panesToRescan: Set<FilePaneID> = [destinationPane]
        if let sourcePane {
            panesToRescan.insert(sourcePane)
        }
        if dualPaneEnabled {
            for source in sources {
                if let pane = paneForDirectory(source.deletingLastPathComponent()) {
                    panesToRescan.insert(pane)
                }
            }
        }

        for pane in panesToRescan where pane != destinationPane {
            loadDirectory(at: paneCurrentURL(pane), pane: pane, rescan: true)
        }
    }

    var sortStatusLabel: String {
        "\(sortKey.rawValue) \(sortOrder.indicator)"
    }

    var imageGalleryEntries: [FileEntry] {
        displayedEntries.filter { !$0.isDirectory && PreviewLoader.isImageFile($0.url) }
    }

    var isImageGalleryActive: Bool {
        showingPreview && previewImage != nil && imageGalleryEntries.count > 1
    }

    var previewImagePositionLabel: String {
        guard let previewImageIndex, imageGalleryEntries.indices.contains(previewImageIndex) else {
            return ""
        }
        return "\(previewImageIndex + 1) / \(imageGalleryEntries.count)"
    }

    var isMediaPlaybackActive: Bool { media.isMediaPlaybackActive }

    var isPinnedMediaActive: Bool { media.isPinnedMediaActive }

    var needsDetachedMediaPlaybackHost: Bool {
        media.needsDetachedMediaPlaybackHost && media.audioPlayer.webKitController != nil
    }

    var needsDockedMediaPlaybackHost: Bool {
        media.needsDockedMediaPlaybackHost && media.audioPlayer.webKitController != nil
    }

    var isMediaQueueActive: Bool { media.isMediaQueueActive }

    var mediaQueuePositionLabel: String { media.mediaQueuePositionLabel }

    var mediaQueueScopeLabel: String { media.mediaQueueScopeLabel }

    var canGoUp: Bool {
        canGoUp(in: activePane)
    }

    var selectedEntries: [FileEntry] {
        selectedEntries(for: activePane)
    }

    var selectedEntry: FileEntry? {
        selectedEntry(for: activePane)
    }

    var hasSelection: Bool { !paneSelectedURLs(activePane).isEmpty }

    var canRenameSelection: Bool { selectedEntries.count == 1 }

    var canRename: Bool { hasSelection }

    var canBatchRename: Bool { selectedEntries.count >= 1 }

    var canUndo: Bool { undoStack.canUndo }

    var batchRenamePreview: [BatchRename.PlannedRename] {
        BatchRename.plan(for: selectedEntries, request: batchRenameRequest)
    }

    var canPreviewSelection: Bool {
        guard selectedEntries.count == 1, let entry = selectedEntry else { return false }
        return !entry.isDirectory && PreviewLoader.canPreview(entry.url)
    }

    var quickLookCandidateURLs: [URL] {
        selectedEntries
            .filter { PreviewLoader.prefersQuickLook(for: $0.url, isDirectory: $0.isDirectory) }
            .map(\.url)
    }

    var canQuickLookSelection: Bool {
        QuickLookPreviewCoordinator.shared.isPanelVisible || !quickLookCandidateURLs.isEmpty
    }

    func isSelected(_ entry: FileEntry) -> Bool {
        isSelected(entry, in: activePane)
    }

    func clearSelection(pane: FilePaneID? = nil) {
        let targetPane = pane ?? activePane
        navigation.clearSelectionState(pane: targetPane)
        if targetPane == activePane, !previewMinimized {
            stopPreviewPlayback()
        }
    }

    func selectAll() {
        let pane = activePane
        let items = displayedEntries(for: pane)
        guard !items.isEmpty else { return }
        navigation.applySelectionState(
            FileSelectionLogic.selectAll(displayedEntries: items),
            pane: pane
        )
        updatePreviewForPrimarySelection(previousURL: nil, pane: pane)
        setStatus("SELECTED ALL — \(items.count) ENTRIES")
    }

    var hasClipboardItems: Bool { transfers.hasClipboardItems }

    var canPaste: Bool {
        canPaste(into: paneCurrentURL(activePane))
    }

    func canPaste(into directory: URL) -> Bool {
        transfers.canPaste(into: directory, trashURL: trashURL)
    }

    func refresh() {
        rescanDirectory()
    }

    func rescanDirectory(pane: FilePaneID? = nil) {
        playInterfaceTap()
        let targetPane = pane ?? activePane
        loadDirectory(
            at: paneCurrentURL(targetPane),
            pane: targetPane,
            restoreSelection: paneSelectedURLs(targetPane),
            focusURL: panePrimarySelectedURL(targetPane),
            rescan: true
        )
    }

    func goTo(_ url: URL, pane: FilePaneID? = nil) {
        playInterfaceTap()
        let targetPane = pane ?? activePane
        setActivePane(targetPane)
        guard isAccessiblePath(url) else {
            setStatus("ACCESS DENIED — INVALID PATH")
            return
        }
        let target = url.standardizedFileURL
        if target.hasDirectoryPath, target != trashURL {
            collections.recordRecent(target, excluding: [trashURL.path])
        }
        loadDirectory(at: target, pane: targetPane)
    }

    func openStarredItem(_ item: StarredItem) {
        if item.isDirectory {
            goTo(item.url)
        } else {
            let parent = item.url.deletingLastPathComponent()
            goTo(parent)
            if let entry = entries.first(where: { $0.url.standardizedFileURL == item.url.standardizedFileURL }) {
                select(entry)
                preview(entry)
            } else {
                loadDirectory(at: parent, selectURL: item.url)
            }
        }
    }

    func toggleStar(for entry: FileEntry) {
        let starred = collections.toggleStar(for: entry)
        setStatus(starred ? "STARRED — \(entry.name.uppercased())" : "UNSTARRED — \(entry.name.uppercased())")
    }

    func removeStarredItem(_ item: StarredItem) {
        collections.removeStarred(item)
        setStatus("REMOVED FAVORITE — \(item.label)")
    }

    func removeRecentFolder(_ folder: RecentFolder) {
        collections.removeRecent(folder)
        setStatus("REMOVED RECENT — \(folder.label)")
    }

    func putBackSelectedFromTrash() {
        guard isViewingTrash else {
            setStatus("PUT BACK — OPEN TRASH FIRST")
            return
        }
        guard selectedEntries.count == 1, let entry = selectedEntry else {
            setStatus("PUT BACK — SELECT ONE TRASH ITEM")
            return
        }

        guard let info = TrashPutBackExecutor.putBackInfo(for: entry.url, undoStack: undoStack) else {
            setStatus("PUT BACK UNAVAILABLE — ORIGINAL PATH UNKNOWN")
            return
        }

        isProcessing = true
        setStatus("PUT BACK — \(entry.name.uppercased()) → \(info.originalPathLabel)", processing: true)

        do {
            let destination = try TrashPutBackExecutor.putBack(
                trashedURL: entry.url,
                undoStack: undoStack,
                fileManager: fileManager
            )
            loadDirectory(at: paneCurrentURL(activePane), pane: activePane)
            refreshTrashItemCount()
            setStatus("PUT BACK — RESTORED TO \(destination.deletingLastPathComponent().path.uppercased())")
        } catch {
            setStatus("PUT BACK FAILED — \(error.localizedDescription.uppercased())")
        }

        isProcessing = false
    }

    var canPutBackSelectedFromTrash: Bool {
        guard isViewingTrash, selectedEntries.count == 1, let entry = selectedEntry else { return false }
        return TrashPutBackExecutor.canPutBack(for: entry.url, undoStack: undoStack)
    }

    func putBackDestinationLabel(for entry: FileEntry) -> String? {
        TrashPutBackExecutor.putBackInfo(for: entry.url, undoStack: undoStack)?.originalPathLabel
    }

    func beginPathEditing() {
        dismissContextMenu()
        navigation.beginPathEditing(pathValue: pathInputValue)
        setStatus("ENTER PATH — RETURN TO NAVIGATE, ESC TO CANCEL")
    }

    func cancelPathEditing() {
        guard isEditingPath else { return }
        navigation.cancelPathEditing()
        setStatus("PATH ENTRY CANCELLED")
    }

    func commitPathEditing() {
        guard let text = navigation.finishPathEditing() else { return }

        guard let url = resolvePathInput(text) else {
            setStatus("INVALID PATH")
            return
        }
        guard isAccessiblePath(url) else {
            setStatus("ACCESS DENIED — INVALID PATH")
            return
        }

        let target = url.standardizedFileURL
        if target == paneCurrentURL(activePane).standardizedFileURL {
            setStatus("ALREADY AT \(pathDisplay)")
            return
        }
        goTo(target, pane: activePane)
    }

    func goUp(pane: FilePaneID? = nil) {
        playInterfaceTap()
        let targetPane = pane ?? activePane
        guard canGoUp(in: targetPane) else {
            setStatus("ALREADY AT ROOT DIRECTORY")
            return
        }
        goTo(paneCurrentURL(targetPane).deletingLastPathComponent(), pane: targetPane)
    }

    func select(_ entry: FileEntry, modifiers: NSEvent.ModifierFlags = [], pane: FilePaneID? = nil) {
        SelectionPreviewPipeline.select(
            entry,
            modifiers: modifiers,
            pane: pane,
            navigation: navigation,
            preview: preview,
            callbacks: selectionPreviewCallbacks
        )
    }

    func selectAdjacentEntry(offset: Int, extending: Bool = false) {
        let pane = activePane
        let items = displayedEntries(for: pane)
        guard let nextIndex = FileSelectionLogic.adjacentIndex(
            displayedEntries: items,
            currentPrimary: panePrimarySelectedURL(pane),
            selectedURLs: paneSelectedURLs(pane),
            offset: offset
        ) else { return }

        let next = items[nextIndex]
        if extending {
            select(next, modifiers: [.shift], pane: pane)
        } else {
            select(next, pane: pane)
        }
    }

    private func updatePreviewForPrimarySelection(previousURL: URL?, pane: FilePaneID = .primary) {
        SelectionPreviewPipeline.updatePreviewForPrimarySelection(
            previousURL: previousURL,
            pane: pane,
            navigation: navigation,
            preview: preview,
            callbacks: selectionPreviewCallbacks
        )
    }

    private func cancelPendingPreview() {
        preview.cancelPendingPreview()
    }

    /// Schedules a preview load. Selection changes are debounced; explicit preview is immediate.
    private func schedulePreview(_ entry: FileEntry, immediate: Bool) {
        SelectionPreviewPipeline.schedulePreview(
            entry,
            immediate: immediate,
            preview: preview,
            callbacks: selectionPreviewCallbacks
        )
    }

    private var selectionPreviewCallbacks: SelectionPreviewCallbacks {
        SelectionPreviewCallbacks(
            isPreviewPinned: { [weak self] in
                guard let self else { return true }
                return self.previewMinimized || self.mediaPlayerDetached
            },
            showingPreview: { [weak self] in self?.showingPreview ?? false },
            activatePane: { [weak self] pane in
                self?.setActivePane(pane)
            },
            updateSelectionStatus: { [weak self] entry, pane in
                self?.updateSelectionStatus(focused: entry, pane: pane)
            },
            syncQuickLook: { [weak self] in
                self?.syncQuickLookToSelection()
            },
            stopPreviewPlayback: { [weak self] in
                self?.stopPreviewPlayback()
            },
            loadPreview: { [weak self] entry in
                self?.preview(entry)
            },
            stillCurrent: { [weak self] targetURL in
                guard let self else { return nil }
                guard self.panePrimarySelectedURL(self.activePane)?.standardizedFileURL == targetURL else {
                    return nil
                }
                guard let current = self.selectedEntry(for: self.activePane),
                      current.url.standardizedFileURL == targetURL else {
                    return nil
                }
                return current
            }
        )
    }

    private func updateSelectionStatus(focused entry: FileEntry, pane: FilePaneID = .primary) {
        let count = selectedEntries(for: pane).count
        if count > 1 {
            setStatus("SELECTED \(count) ENTRIES")
            return
        }

        let hint = entry.isApplicationBundle ? "DOUBLE-CLICK TO LAUNCH"
            : entry.isDirectory ? "DOUBLE-CLICK TO OPEN — SPACE FOR QUICK LOOK"
            : DiskImageSupport.isDiskImage(entry.url) && !isViewingTrash(in: pane) ? "DOUBLE-CLICK TO MOUNT"
            : PreviewLoader.canPreview(entry.url) ? "DOUBLE-CLICK TO OPEN IN DEFAULT APP"
            : "SPACE FOR QUICK LOOK"
        setStatus("SELECTED: \(entry.name.uppercased()) — \(hint)")
    }

    func activate(_ entry: FileEntry, pane: FilePaneID? = nil, openInNewTab: Bool = false) {
        let targetPane = pane ?? activePane
        setActivePane(targetPane)
        if openInNewTab, entry.isDirectory, targetPane == .primary {
            newSectorTab(at: entry.url)
            return
        }
        if entry.isApplicationBundle {
            launchApplication(entry)
        } else if entry.isDirectory {
            goTo(entry.url, pane: targetPane)
        } else if DiskImageSupport.isDiskImage(entry.url), !isViewingTrash(in: targetPane) {
            mountAndOpenDiskImage(entry)
        } else {
            openExternally(entry)
        }
    }

    func activateSelected() {
        guard let selectedEntry else {
            setStatus("OPEN: SELECT AN ENTRY FIRST")
            return
        }
        activate(selectedEntry)
    }

    func closeEngineeringDisplay() {
        applyEngineeringClosedFromMain()
        setStatus("ENGINEERING DISPLAY CLOSED")
    }

    func engineeringDisplayWindowClosed() {
        guard engineeringDisplayDetached else { return }
        _ = applyEngineeringSession { session in
            session.closedExternally()
            return true
        }
        setStatus("ENGINEERING DISPLAY CLOSED")
    }

    func purgeNetworkMediaCache() {
        guard NetworkMediaCache.canPurgeCache else {
            setStatus("PURGE REFUSED — STAGING IN PROGRESS")
            return
        }
        let purged = NetworkMediaCache.purgeCache()
        syncNetworkSectorTelemetry()
        if purged.fileCount == 0 {
            setStatus("NETWORK CACHE ALREADY EMPTY")
        } else {
            setStatus("NETWORK CACHE PURGED — \(purged.fileCount) FILES · \(purged.sizeLabel)")
        }
    }

    func syncNetworkSectorTelemetry() {
        telemetry.syncNetworkSectorTelemetry()
    }

    func syncPipelineTelemetry() async {
        let snapshot = await media.audioPlayer.pipelineTelemetrySnapshot() ?? .idle
        telemetry.setPipelineTelemetry(snapshot)
    }

    func syncPreviewMediaTelemetry() async {
        let pipeline = await media.audioPlayer.pipelineTelemetrySnapshot() ?? telemetry.pipelineTelemetry
        let isFFmpegEncoding = pipeline.isTranscoding
        let hlsActive = pipeline.hlsSegmentCount != nil
        let isVideo = media.previewVideoURL != nil
        let sourceURL = media.previewVideoURL ?? media.previewAudioURL

        let playerSnapshot: PlayerPlaybackSnapshot = if sourceURL != nil {
            media.audioPlayer.playbackTelemetrySnapshot(
                isVideo: isVideo,
                isFFmpegEncoding: isFFmpegEncoding,
                hlsActive: hlsActive
            )
        } else {
            PlayerPlaybackSnapshot(
                sourceURL: nil,
                stagedCacheURL: nil,
                isVideo: false,
                playbackBackend: "IDLE",
                auxiliaryBackend: nil,
                modeLabel: nil,
                playbackState: media.audioPlayer.state.telemetryLabel,
                progress: 0,
                transcodeProgress: nil,
                transcodeProgressLabel: nil,
                isTranscoding: false
            )
        }

        let codecs = await telemetry.probedCodecs(for: sourceURL)

        let snapshot = PreviewMediaTelemetry.build(
            player: playerSnapshot,
            videoCodec: codecs.video,
            audioCodec: codecs.audio,
            queueTrackLabel: media.mediaQueuePositionLabel,
            queueScope: media.mediaQueueScopeLabel,
            shuffleEnabled: media.mediaQueueShuffleEnabled,
            repeatMode: media.mediaQueueRepeatMode,
            autoAdvanceEnabled: media.mediaQueueAutoAdvance,
            queueActive: media.isMediaQueueActive
        )
        telemetry.setPreviewMediaTelemetry(snapshot)
    }

    func runPipelineTest() {
        guard let url = pipelineTestTargetURL else {
            setStatus("PIPELINE TEST — SELECT A MEDIA FILE")
            return
        }

        let fileName = url.lastPathComponent.uppercased()
        setStatus("PIPELINE TEST — PROBING \(fileName)...", processing: true)
        pipelineTestResult = nil

        Task {
            let result = await MediaPipelineDiagnostics.diagnose(url: url)
            pipelineTestResult = result
            pipelineCapabilities = MediaPipelineDiagnostics.capabilityMatrix()
            setStatus("PIPELINE TEST — \(result.verdict.rawValue) — \(fileName)")
        }
    }

    var pipelineTestTargetName: String? {
        pipelineTestTargetURL?.lastPathComponent.uppercased()
    }

    private var pipelineTestTargetURL: URL? {
        if let previewVideoURL { return previewVideoURL }
        if let previewAudioURL { return previewAudioURL }
        if let focus = panePrimarySelectedURL(activePane),
           PreviewLoader.isVideoFile(focus) || PreviewLoader.isAudioFile(focus) {
            return focus
        }
        return nil
    }

    func refreshEngineeringTelemetry() async {
        engineeringTelemetry = await SystemTelemetryLoader.load(currentURL: currentURL)
        syncNetworkSectorTelemetry()
        pipelineCapabilities = MediaPipelineDiagnostics.capabilityMatrix()
        await syncPipelineTelemetry()
        await syncPreviewMediaTelemetry()
        if let system = engineeringTelemetry?.system {
            appendEngineeringMetricsHistory(from: system)
        }
        await refreshStorageIntelligence()
    }

    func refreshEngineeringSystemStats(includeStorage: Bool = false) async {
        let system = await SystemTelemetryLoader.sampleSystemResources(for: currentURL)
        if var report = engineeringTelemetry {
            report.system = system
            if engineeringTelemetry != report { engineeringTelemetry = report }
        } else {
            engineeringTelemetry = await SystemTelemetryLoader.load(currentURL: currentURL)
        }
        syncNetworkSectorTelemetry()
        await syncPipelineTelemetry()
        await syncPreviewMediaTelemetry()
        appendEngineeringMetricsHistory(from: system)
        if includeStorage {
            await refreshStorageIntelligence()
        }
    }

    func refreshStorageIntelligence() async {
        async let trash = TrashManifestLoader.load()

        let folderName: String = if isViewingTrash {
            "TRASH"
        } else if currentURL.lastPathComponent.isEmpty {
            "ROOT"
        } else {
            currentURL.lastPathComponent
        }

        let sector: SectorAnalysisSnapshot = if isViewingTrash {
            SectorAnalyzer.snapshot(from: entries, folderName: folderName)
        } else {
            await SectorAnalyzer.snapshot(for: currentURL)
        }

        trashManifest = await trash
        sectorAnalysis = sector
        capacityForecast = engineeringMetricsHistory.capacityForecast
    }

    func scanCurrentSector() {
        guard !isSectorScanning else { return }
        isSectorScanning = true
        sectorScanReport = nil
        let folder = sectorAnalysis.folderName
        setStatus("SECTOR SCAN — ANALYZING \(folder)...", processing: true)

        let snapshotEntries = entries
        let scanURL = currentURL
        let viewingTrash = isViewingTrash

        Task {
            let report: SectorScanReport = if viewingTrash {
                await Task.detached(priority: .userInitiated) {
                    SectorAnalyzer.scan(entries: snapshotEntries)
                }.value
            } else {
                await SectorAnalyzer.scan(for: scanURL)
            }

            sectorScanReport = report
            isSectorScanning = false
            if report.isClear {
                setStatus("SECTOR SCAN — CLEAR — \(folder)")
            } else {
                setStatus("SECTOR SCAN — \(report.statusLabel)")
            }
        }
    }

    private func appendEngineeringMetricsHistory(from system: SystemResourceTelemetry) {
        telemetry.appendMetricsHistory(from: system)
    }

    var isAlertPostureActive: Bool { interfaceSettings.isAlertPostureActive }

    func setAlertPosture(_ posture: LCARSAlertPosture) {
        guard alertPosture != posture else { return }
        if posture == .nominal {
            dismissAlertPosture()
            return
        }
        let previousPosture = alertPosture
        // Sound first (preloaded) — do not wait on voice or status log.
        if previousPosture == .redAlert, posture != .redAlert {
            LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
        }
        switch posture {
        case .nominal:
            break
        case .yellowAlert:
            LCARSSoundEffect.yellowAlert.play()
        case .redAlert:
            LCARSSoundEffect.redAlert(looping: true).play()
        }

        interfaceSettings.applyPosture(posture)
        announcePostureChange(from: previousPosture, to: posture)
    }

    func dismissAlertPosture() {
        guard alertPosture != .nominal else { return }
        let previous = alertPosture
        // Stop klaxon immediately, then stand-down chirp (engine prewarmed).
        LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
        LCARSSoundEffect.standDown.play()

        interfaceSettings.applyPosture(.nominal)

        // Voice and status after audio so stand-down is not delayed by speech setup.
        if voiceEnabled {
            Task { @MainActor in
                await Task.yield()
                LCARSVoiceAnnouncer.shared.announce(LCARSAlertPosture.nominal.dismissVoiceLine)
            }
        }
        setStatus("STANDING DOWN — \(previous.rawValue) CLEARED")
    }

    private func refreshAlertMode() {
        interfaceSettings.refreshAlertMode()
    }

    private func announcePostureChange(from previous: LCARSAlertPosture, to posture: LCARSAlertPosture) {
        // Sounds for yellow/red are started in setAlertPosture before the UI transaction.
        switch posture {
        case .nominal:
            break
        case .yellowAlert:
            if voiceEnabled {
                Task { @MainActor in
                    await Task.yield()
                    LCARSVoiceAnnouncer.shared.announce(posture.enterVoiceLine)
                }
            }
            setStatus("YELLOW ALERT — CAUTION STATIONS")
        case .redAlert:
            if voiceEnabled {
                Task { @MainActor in
                    await Task.yield()
                    LCARSVoiceAnnouncer.shared.announce(posture.enterVoiceLine)
                }
            }
            setStatus("RED ALERT — BATTLE STATIONS")
        }
        _ = previous
    }

    func setSoundEnabled(_ enabled: Bool) {
        interfaceSettings.applySoundEnabled(enabled)
        if !enabled {
            LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
        } else {
            LCARSSoundEffect.acknowledgment.play()
        }
        setStatus(enabled ? "AUDIO INTERFACE ENABLED" : "AUDIO INTERFACE MUTED")
    }

    func setVoiceEnabled(_ enabled: Bool) {
        interfaceSettings.applyVoiceEnabled(enabled)
        if enabled {
            LCARSVoiceAnnouncer.shared.announce("Computer voice online")
        }
        setStatus(enabled ? "COMPUTER VOICE ENABLED" : "COMPUTER VOICE OFFLINE")
    }

    func showHelp() {
        dismissContextMenu()
        activeDialog = .help
        setStatus("HELP — OPERATIONAL REFERENCE")
    }

    func revealHelpFile() {
        LCARSHelpFileLocator.revealInFinder()
        setStatus("HELP FILE REVEALED IN FINDER")
    }

    func requestNewFolder() {
        dismissContextMenu()
        guard !isViewingTrash else {
            setStatus("CANNOT CREATE FOLDERS IN TRASH")
            return
        }
        dialogText = ""
        activeDialog = .newFolder
    }

    func requestRename() {
        dismissContextMenu()
        if selectedEntries.count > 1 {
            requestBatchRename()
            return
        }
        guard canRenameSelection, let selectedEntry else {
            setStatus("RENAME: SELECT ONE ENTRY")
            return
        }
        dialogText = selectedEntry.name
        activeDialog = .rename
    }

    func requestBatchRename() {
        dismissContextMenu()
        guard canBatchRename else {
            setStatus("BATCH RENAME: SELECT ENTRIES FIRST")
            return
        }
        dialogs.beginBatchRename()
    }

    func requestDelete() {
        dismissContextMenu()
        guard hasSelection else {
            setStatus("DELETE: SELECT AN ENTRY FIRST")
            return
        }
        activeDialog = .delete
    }

    var deleteConfirmationMessage: String {
        let items = selectedEntries
        if isViewingTrash {
            if items.count == 1 {
                return "PERMANENTLY DELETE \"\(items[0].name.uppercased())\"? THIS CANNOT BE UNDONE."
            }
            return "PERMANENTLY DELETE \(items.count) SELECTED ITEMS? THIS CANNOT BE UNDONE."
        }
        if items.count == 1 {
            return "MOVE \"\(items[0].name.uppercased())\" TO TRASH?"
        }
        return "MOVE \(items.count) SELECTED ITEMS TO TRASH?"
    }

    var emptyTrashConfirmationMessage: String {
        let count = isViewingTrash ? paneEntries(activePane).count : trashItemCount
        if count == 1 {
            return "PERMANENTLY DELETE 1 ITEM IN TRASH? THIS CANNOT BE UNDONE."
        }
        return "PERMANENTLY DELETE ALL \(count) ITEMS IN TRASH? THIS CANNOT BE UNDONE."
    }

    func requestEmptyTrash() {
        dismissContextMenu()
        guard canEmptyTrash else {
            setStatus("TRASH ALREADY EMPTY")
            return
        }
        activeDialog = .emptyTrash
    }

    var selectedLocationEditorDraft: LocationShortcut? {
        dialogs.selectedLocationEditorDraft
    }

    func showLocationsEditor(selecting id: UUID? = nil) {
        dismissContextMenu()
        dialogs.beginLocationsEditor(selecting: id)
        setStatus("EDITING LOCATION SHORTCUTS")
    }

    func addLocationEditorEntry(useCurrentDirectory: Bool = false) {
        if useCurrentDirectory, !isViewingTrash {
            let directory = paneCurrentURL(activePane)
            dialogs.addLocationEditorEntry(label: defaultPinLabel(for: directory), url: directory)
        } else {
            dialogs.addLocationEditorEntry(label: "NEW", url: rootURL)
        }
    }

    func removeSelectedLocationEditorEntry() {
        dialogs.removeSelectedLocationEditorEntry()
    }

    func canMoveSelectedLocationEditorEntry(offset: Int) -> Bool {
        dialogs.canMoveSelectedLocationEditorEntry(offset: offset)
    }

    func moveSelectedLocationEditorEntry(offset: Int) {
        dialogs.moveSelectedLocationEditorEntry(offset: offset)
    }

    func resetLocationsEditorToDefaults() {
        dialogs.resetLocationsEditorToDefaults(home: fileManager.homeDirectoryForCurrentUser)
        setStatus("LOCATIONS RESET TO DEFAULTS — SAVE TO APPLY")
    }

    func saveLocationsEditor() {
        switch dialogs.saveLocationsEditor(resolvePath: resolvePathInput) {
        case .empty:
            setStatus("LOCATIONS: KEEP AT LEAST ONE VALID ENTRY")
        case .saved(let count):
            setStatus("LOCATIONS UPDATED — \(count) SHORTCUT(S)")
        }
    }

    func cancelLocationsEditor() {
        dialogs.cancelLocationsEditor()
        setStatus("LOCATION EDIT CANCELLED")
    }

    func requestAddPinnedDirectory() {
        dismissContextMenu()
        let url = pinTargetURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            setStatus("PIN: NOT A VALID DIRECTORY")
            return
        }
        if collections.isPinned(url) {
            setStatus("PIN: DIRECTORY ALREADY PINNED")
            return
        }
        dialogs.beginPinDialog(url: url, label: defaultPinLabel(for: url))
    }

    func removePinnedDirectory(_ pin: PinnedDirectory) {
        collections.removePin(pin)
        setStatus("UNPINNED: \(pin.label.uppercased())")
    }

    func confirmDialog() {
        switch activeDialog {
        case .newFolder:
            createFolder(named: dialogText)
        case .rename:
            renameSelected(to: dialogText)
        case .delete:
            deleteSelected()
        case .emptyTrash:
            emptyTrash()
        case .addPin:
            addPinnedDirectory(named: dialogText)
        case .batchRename:
            performBatchRename()
            return
        case .conflictResolve:
            return
        case .replacementStashRecovery:
            restorePendingReplacementStashes()
            return
        case .fileInfo, .enterpriseSchematic, .engineeringDisplay, .help, .moveTo, .editLocations:
            break
        case .none:
            break
        }
        activeDialog = nil
        pendingPinURL = nil
        fileInfoReport = nil
    }

    func cancelDialog() {
        dismissContextMenu()
        if activeDialog == .conflictResolve {
            cancelConflict()
            return
        }
        if activeDialog == .batchRename {
            dialogs.resetBatchRename()
        }
        if activeDialog == .editLocations {
            dialogs.clearLocationEditor()
        }
        if activeDialog == .replacementStashRecovery {
            // Defer decision — stashes remain on disk and in the registry for the next launch.
            pendingReplacementStashes = []
            activeDialog = nil
            setStatus("REPLACEMENT STASH RECOVERY DEFERRED")
            return
        }
        activeDialog = nil
        pendingPinURL = nil
        fileInfoReport = nil
        pendingConflict = nil
        clearMovePickerState()
        setStatus("OPERATION CANCELLED")
    }

    func cancelConflict() {
        let returnDialog = pendingConflict?.returnDialog
        pendingConflict = nil
        activeDialog = returnDialog
        setStatus(returnDialog == .moveTo ? "MOVE TO — SELECT DESTINATION" : "CONFLICT RESOLUTION CANCELLED")
    }

    func resolveConflict(_ resolution: ConflictResolution) {
        guard let pending = pendingConflict else { return }
        pendingConflict = nil
        activeDialog = pending.returnDialog

        switch pending.kind {
        case .move(let sources, let destinationDirectory):
            if pending.returnDialog != .moveTo {
                clearMovePickerState()
            }
            performMoves(sources: sources, to: destinationDirectory, conflictResolution: resolution)
        case .paste(let clipboard, let destinationDirectory, let keepViewingCurrentDirectory):
            performPaste(
                clipboard: clipboard,
                into: destinationDirectory,
                keepViewingCurrentDirectory: keepViewingCurrentDirectory,
                conflictResolution: resolution
            )
        case .duplicate(let sources, let directory):
            performDuplicates(sources: sources, in: directory, conflictResolution: resolution)
        case .dragDrop(let sources, let destinationDirectory, let operation):
            performDragDropTransfer(
                sources: sources,
                to: destinationDirectory,
                operation: operation,
                conflictResolution: resolution
            )
        }
    }

    func performUndo() {
        do {
            let message = try undoStack.performUndo(fileManager: fileManager)
            refreshTrashItemCount()
            loadDirectory(at: paneCurrentURL(activePane), pane: activePane)
            if dualPaneEnabled {
                loadDirectory(at: paneCurrentURL(.secondary), pane: .secondary)
            }
            setStatus(message)
        } catch {
            setStatus("UNDO FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    func showFileInfo(for url: URL) {
        dismissContextMenu()
        let title = url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent
        fileInfoReport = FileInfoReport.loading(title: title)
        activeDialog = .fileInfo
        setStatus("LOADING FILE INFO...", processing: true)

        Task {
            let report = await FileInfoLoader.load(for: url)
            guard activeDialog == .fileInfo else { return }
            fileInfoReport = report
            isProcessing = false
            setStatus("FILE INFO — \(report.title.uppercased())")
        }
    }

    func showFileInfoForSelection() {
        if let previewVideoURL {
            showFileInfo(for: previewVideoURL)
            return
        }
        if let previewAudioURL {
            showFileInfo(for: previewAudioURL)
            return
        }
        if let previewDocumentURL {
            showFileInfo(for: previewDocumentURL)
            return
        }
        guard let selectedEntry else {
            setStatus("FILE INFO: SELECT AN ENTRY FIRST")
            return
        }
        showFileInfo(for: selectedEntry.url)
    }

    func dismissContextMenu() {
        dialogs.dismissContextMenu()
    }

    func showFileContextMenu(for entry: FileEntry, at windowLocation: CGPoint, pane: FilePaneID = .primary) {
        setActivePane(pane)
        if !isSelected(entry, in: pane) {
            select(entry, pane: pane)
        }
        presentAssembled(
            ContextMenuAssembler.fileMenu(entry: entry, capabilities: fileContextCapabilities(for: entry, pane: pane)),
            at: windowLocation
        )
    }

    func showDirectoryContextMenu(at windowLocation: CGPoint, pane: FilePaneID = .primary) {
        setActivePane(pane)
        presentAssembled(
            ContextMenuAssembler.directoryMenu(capabilities: directoryContextCapabilities(pane: pane)),
            at: windowLocation
        )
    }

    func showPinContextMenu(for pin: PinnedDirectory, at windowLocation: CGPoint) {
        presentAssembled(ContextMenuAssembler.pinMenu(id: pin.id, label: pin.label), at: windowLocation)
    }

    func showRecentContextMenu(for folder: RecentFolder, at windowLocation: CGPoint) {
        presentAssembled(ContextMenuAssembler.recentMenu(id: folder.id, label: folder.label), at: windowLocation)
    }

    func showStarredContextMenu(for item: StarredItem, at windowLocation: CGPoint) {
        presentAssembled(ContextMenuAssembler.starredMenu(id: item.id, label: item.label), at: windowLocation)
    }

    func showLocationContextMenu(for shortcut: LocationShortcut, at windowLocation: CGPoint) {
        presentAssembled(
            ContextMenuAssembler.locationMenu(id: shortcut.id, label: shortcut.label),
            at: windowLocation
        )
    }

    func removeLocationShortcut(_ id: UUID) {
        guard dialogs.removeLocationShortcut(id) else {
            setStatus("LOCATIONS: KEEP AT LEAST ONE SHORTCUT")
            return
        }
        setStatus("LOCATION REMOVED")
    }

    func performContextAction(_ action: LCARSContextAction) {
        switch action {
        case .showOpenWith, .openWithBack:
            return
        case .openWithApp(let path):
            dismissContextMenu()
            openWithApplication(at: URL(fileURLWithPath: path))
        case .openWithOther:
            dismissContextMenu()
            requestOpenWithOther()
        case .open:
            dismissContextMenu()
            activateSelected()
        case .preview:
            dismissContextMenu()
            previewSelected()
        case .quickLook:
            dismissContextMenu()
            quickLookSelected()
        case .reveal:
            dismissContextMenu()
            revealSelected()
        case .copy:
            dismissContextMenu()
            copySelected()
        case .cut:
            dismissContextMenu()
            cutSelected()
        case .paste:
            dismissContextMenu()
            pasteIntoCurrentDirectory()
        case .pasteIntoDirectory(let url):
            dismissContextMenu()
            paste(
                into: url,
                keepViewingCurrentDirectory: url.standardizedFileURL == paneCurrentURL(activePane).standardizedFileURL
            )
        case .duplicate:
            dismissContextMenu()
            duplicateSelected()
        case .moveTo:
            dismissContextMenu()
            requestMoveTo()
        case .rename:
            dismissContextMenu()
            requestRename()
        case .delete:
            dismissContextMenu()
            requestDelete()
        case .emptyTrash:
            dismissContextMenu()
            requestEmptyTrash()
        case .sortByName:
            dismissContextMenu()
            applySort(key: .name)
        case .sortBySize:
            dismissContextMenu()
            applySort(key: .size)
        case .sortByDate:
            dismissContextMenu()
            applySort(key: .date)
        case .densityList:
            dismissContextMenu()
            setListDensity(.list)
        case .densityCompact:
            dismissContextMenu()
            setListDensity(.compact)
        case .toggleHiddenFiles:
            dismissContextMenu()
            toggleShowHiddenFiles()
        case .toggleThumbnails:
            dismissContextMenu()
            toggleShowThumbnails()
        case .toggleDualPane:
            dismissContextMenu()
            toggleDualPane()
        case .newSectorTab:
            dismissContextMenu()
            newSectorTab()
        case .openInNewTab:
            dismissContextMenu()
            if let entry = selectedEntry, entry.isDirectory {
                newSectorTab(at: entry.url)
            }
        case .selectSectorTab(let id):
            dismissContextMenu()
            selectSectorTab(id)
        case .closeSectorTab(let id):
            dismissContextMenu()
            closeSectorTab(id)
        case .extractArchive:
            dismissContextMenu()
            extractSelectedArchive()
        case .compressToZip:
            dismissContextMenu()
            compressSelected(to: .zip)
        case .compressTo7z:
            dismissContextMenu()
            compressSelected(to: .sevenZip)
        case .setYellowAlert:
            dismissContextMenu()
            setAlertPosture(.yellowAlert)
        case .setRedAlert:
            dismissContextMenu()
            setAlertPosture(.redAlert)
        case .dismissAlertPosture:
            dismissContextMenu()
            dismissAlertPosture()
        case .pin:
            dismissContextMenu()
            requestAddPinnedDirectory()
        case .openPinned(let id):
            dismissContextMenu()
            if let pin = collections.pin(id: id) {
                goTo(pin.url)
            }
        case .removePin(let id):
            dismissContextMenu()
            if let pin = collections.pin(id: id) {
                removePinnedDirectory(pin)
            }
        case .putBack:
            dismissContextMenu()
            putBackSelectedFromTrash()
        case .star, .unstar:
            dismissContextMenu()
            if let entry = selectedEntry {
                toggleStar(for: entry)
            }
        case .openRecent(let id):
            dismissContextMenu()
            if let folder = collections.recent(id: id) {
                goTo(folder.url)
            }
        case .removeRecent(let id):
            dismissContextMenu()
            if let folder = collections.recent(id: id) {
                removeRecentFolder(folder)
            }
        case .openStarred(let id):
            dismissContextMenu()
            if let item = collections.starred(id: id) {
                openStarredItem(item)
            }
        case .removeStarred(let id):
            dismissContextMenu()
            if let item = collections.starred(id: id) {
                removeStarredItem(item)
            }
        case .openLocation(let id):
            dismissContextMenu()
            if let shortcut = locationShortcuts.first(where: { $0.id == id }) {
                goTo(shortcut.url)
            }
        case .editLocation(let id):
            dismissContextMenu()
            showLocationsEditor(selecting: id)
        case .removeLocation(let id):
            dismissContextMenu()
            removeLocationShortcut(id)
        case .newFolder:
            dismissContextMenu()
            requestNewFolder()
        case .refresh:
            dismissContextMenu()
            rescanDirectory()
        case .parent:
            dismissContextMenu()
            goUp()
        case .fileInfo:
            dismissContextMenu()
            if let entry = selectedEntry {
                showFileInfo(for: entry.url)
            }
        case .directoryInfo:
            dismissContextMenu()
            showFileInfo(for: paneCurrentURL(activePane))
        case .showPackageContents:
            dismissContextMenu()
            if let entry = selectedEntry {
                goTo(entry.url)
                setStatus("PACKAGE CONTENTS — \(entry.name.uppercased())")
            }
        case .ejectVolume:
            dismissContextMenu()
            ejectMountedVolume()
        }
    }

    var canEjectMountedVolume: Bool {
        DiskImageMountRegistry.canEject(url: paneCurrentURL(activePane))
    }

    private func presentAssembled(_ build: ContextMenuBuild, at windowLocation: CGPoint) {
        let presented = ContextMenuBuilder.items(from: build)
        dialogs.presentContextMenu(header: presented.header, items: presented.items, at: windowLocation)
    }

    private func fileContextCapabilities(for entry: FileEntry, pane: FilePaneID) -> FileContextMenuCapabilities {
        let selected = selectedEntries(for: pane)
        let compressSources = selected.map(\.url)
        let inTrash = isViewingTrash(in: pane)
        return FileContextMenuCapabilities(
            isViewingTrash: inTrash,
            selectionCount: selected.count,
            canPutBack: TrashPutBackExecutor.canPutBack(for: entry.url, undoStack: undoStack),
            putBackDestinationLabel: putBackDestinationLabel(for: entry),
            canAddSectorTab: canAddSectorTab,
            paneIsPrimary: pane == .primary,
            hasClipboardItems: hasClipboardItems,
            canPasteIntoEntry: canPaste(into: entry.url),
            isPinned: collections.isPinned(entry.url),
            isMountRoot: DiskImageMountRegistry.isMountRoot(entry.url),
            isStarred: collections.isStarred(entry.url),
            isDiskImage: DiskImageSupport.isDiskImage(entry.url),
            isMediaFile: PreviewLoader.isVideoFile(entry.url) || PreviewLoader.isAudioFile(entry.url),
            canPreview: PreviewLoader.canPreview(entry.url),
            prefersQuickLook: ArchivePreviewLoader.isArchiveFile(entry.url)
                || PreviewLoader.prefersQuickLook(for: entry.url, isDirectory: entry.isDirectory),
            canExtract: ArchiveOperations.canExtract(entry.url),
            canCompressZip: ArchiveOperations.canCompressToZip(sources: compressSources),
            canCompress7z: ArchiveOperations.canCompressTo7z(sources: compressSources),
            hasSelection: hasSelection,
            canRename: canRename,
            openWithApps: OpenWithResolver.applications(for: entry.url)
                .prefix(OpenWithResolver.maxMenuApps)
                .map { OpenWithAppCapability(name: $0.name, path: $0.bundleURL.path) }
        )
    }

    private func directoryContextCapabilities(pane: FilePaneID) -> DirectoryContextMenuCapabilities {
        let paneURL = paneCurrentURL(pane)
        let inTrash = isViewingTrash(in: pane)
        let header = inTrash
            ? "TRASH"
            : (paneURL.lastPathComponent.isEmpty ? "ROOT" : paneURL.lastPathComponent)
        return DirectoryContextMenuCapabilities(
            isViewingTrash: inTrash,
            canEmptyTrash: canEmptyTrash,
            canEjectVolume: DiskImageMountRegistry.canEject(url: paneURL),
            dualPaneEnabled: dualPaneEnabled,
            paneIsPrimary: pane == .primary,
            canAddSectorTab: canAddSectorTab,
            isAlertPostureActive: isAlertPostureActive,
            sortNameLabel: sortMenuLabel(for: .name),
            sortSizeLabel: sortMenuLabel(for: .size),
            sortDateLabel: sortMenuLabel(for: .date),
            listDensityIsList: listDensity == .list,
            showHiddenFiles: showHiddenFiles,
            showThumbnails: showThumbnails,
            canPaste: canPaste,
            hasSelection: hasSelection,
            canGoUp: canGoUp,
            directoryHeader: header
        )
    }

    private func sortMenuLabel(for key: FileSortKey) -> String {
        sortKey == key ? "✓ \(key.rawValue) \(sortOrder.indicator)" : key.rawValue
    }

    private func openWithApplication(at appURL: URL) {
        guard let entry = selectedEntry, !entry.isDirectory else {
            setStatus("OPEN WITH: SELECT A FILE")
            return
        }

        isProcessing = true
        let appName = OpenWithApplication(bundleURL: appURL).name
        setStatus("OPENING WITH \(appName.uppercased())...", processing: true)

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.promptsUserIfNeeded = true

        NSWorkspace.shared.open(
            [entry.url],
            withApplicationAt: appURL,
            configuration: configuration
        ) { [weak self] _, error in
            Task { @MainActor in
                guard let self else { return }
                self.isProcessing = false
                if let error {
                    self.setStatus("OPEN WITH FAILED: \(error.localizedDescription.uppercased())")
                } else {
                    self.setStatus("OPENED WITH \(appName.uppercased())")
                }
            }
        }
    }

    private func requestOpenWithOther() {
        guard let entry = selectedEntry, !entry.isDirectory else {
            setStatus("OPEN WITH: SELECT A FILE")
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Open With"
        panel.prompt = "Open"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        panel.begin { [weak self] response in
            Task { @MainActor in
                guard let self else { return }
                guard response == .OK, let appURL = panel.url else {
                    self.setStatus("OPEN WITH CANCELLED")
                    return
                }
                self.openWithApplication(at: appURL)
            }
        }
    }

    private var pinTargetURL: URL {
        if let selectedEntry, selectedEntry.isDirectory {
            return selectedEntry.url
        }
        return paneCurrentURL(activePane)
    }

    private func defaultPinLabel(for url: URL) -> String {
        let name = url.lastPathComponent
        return name.isEmpty ? "ROOT" : name
    }

    private func addPinnedDirectory(named rawLabel: String) {
        guard let url = pendingPinURL else { return }
        guard isAccessiblePath(url) else {
            setStatus("PIN: ACCESS DENIED")
            return
        }
        switch collections.addPin(url: url, label: rawLabel) {
        case .invalidLabel:
            setStatus("PIN: INVALID LABEL")
        case .added(let pinnedLabel):
            setStatus("PINNED: \(pinnedLabel.uppercased())")
        }
    }

    func openSelected() {
        guard let selectedEntry else {
            setStatus("OPEN: SELECT AN ENTRY FIRST")
            return
        }
        activate(selectedEntry)
    }

    func revealSelected() {
        guard hasSelection else {
            setStatus("REVEAL: SELECT AN ENTRY FIRST")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(selectedEntries.map(\.url))
        setStatus("REVEALED \(selectedEntries.count) IN FINDER")
    }

    func copySelected() {
        guard hasSelection else {
            setStatus("COPY: SELECT AN ENTRY FIRST")
            return
        }
        copyEntries(selectedEntries)
    }

    func cutSelected() {
        guard hasSelection else {
            setStatus("CUT: SELECT AN ENTRY FIRST")
            return
        }
        cutEntries(selectedEntries)
    }

    func pasteIntoCurrentDirectory() {
        let directory = paneCurrentURL(activePane)
        paste(into: directory, keepViewingCurrentDirectory: true)
    }

    func paste(into destinationDirectory: URL, keepViewingCurrentDirectory: Bool) {
        guard let clipboard = fileClipboard, !clipboard.urls.isEmpty else {
            setStatus("PASTE: CLIPBOARD EMPTY")
            return
        }
        guard canPaste(into: destinationDirectory) else {
            setStatus("PASTE: CANNOT PASTE HERE")
            return
        }

        let conflicts = FileOperations.conflictingSources(
            in: clipboard,
            destinationDirectory: destinationDirectory,
            fileManager: fileManager
        )
        if let message = FileOperations.conflictMessage(
            for: conflicts,
            in: destinationDirectory,
            action: "HANDLE PASTE"
        ) {
            presentConflict(
                kind: .paste(
                    clipboard: clipboard,
                    destinationDirectory: destinationDirectory,
                    keepViewingCurrentDirectory: keepViewingCurrentDirectory
                ),
                message: message,
                returnDialog: nil
            )
            return
        }

        performPaste(
            clipboard: clipboard,
            into: destinationDirectory,
            keepViewingCurrentDirectory: keepViewingCurrentDirectory,
            conflictResolution: nil
        )
    }

    private func performPaste(
        clipboard: FileClipboardState,
        into destinationDirectory: URL,
        keepViewingCurrentDirectory: Bool,
        conflictResolution: ConflictResolution?
    ) {
        let progressVerb = clipboard.operation == .copy ? "COPYING" : "MOVING"
        let successVerb = clipboard.operation == .cut ? "MOVED" : "PASTED"
        transfers.runTransfer(
            verb: progressVerb,
            total: clipboard.urls.count,
            onStatus: { [weak self] message, processing in
                self?.setStatus(message, processing: processing)
            }
        ) { token, onProgress in
            TransferCoordinator.paste(
                clipboard: clipboard,
                into: destinationDirectory,
                conflictResolution: conflictResolution,
                cancellation: token,
                onProgress: onProgress
            )
        } completion: { [weak self] result in
            guard let self else { return }

            let pairs = result.pairs
            let wasCut = clipboard.operation == .cut
            if wasCut {
                if result.cancelled {
                    // Partial cut: clear clipboard only when every source finished moving.
                    let moved = Set(pairs.map { $0.source.standardizedFileURL })
                    let remaining = clipboard.urls.filter {
                        !moved.contains($0.standardizedFileURL)
                    }
                    if remaining.isEmpty {
                        clearFileClipboard()
                    } else {
                        fileClipboard = FileClipboardState(urls: remaining, operation: .cut)
                    }
                } else {
                    clearFileClipboard()
                }
                recordUndoMove(pairs: pairs)
            } else {
                recordUndoCreated(pairs: pairs)
            }

            let destinationPane = paneForDirectory(destinationDirectory) ?? activePane
            if wasCut {
                let movedSources = Set(pairs.map { $0.source.standardizedFileURL })
                if playingURLsIntersect(movedSources) {
                    forceStopPreviewPlayback()
                }
            }
            let sourcePane = wasCut
                ? clipboard.urls.first.flatMap { self.paneForDirectory($0.deletingLastPathComponent()) }
                : nil
            finishTransferUI(
                results: pairs.map(\.destination),
                destinationDirectory: destinationDirectory,
                keepViewingCurrentDirectory: keepViewingCurrentDirectory,
                successVerb: successVerb,
                sourceSet: wasCut ? Set(pairs.map { $0.source.standardizedFileURL }) : [],
                failureCount: result.failureCount,
                cancelled: result.cancelled,
                destinationPane: destinationPane,
                sourcePane: sourcePane
            )
        }
    }

    func extractSelectedArchive() {
        guard let entry = selectedEntry, ArchiveOperations.canExtract(entry.url) else {
            setStatus("EXTRACT: SELECT A ZIP OR 7Z ARCHIVE")
            return
        }

        let archiveURL = entry.url
        let directory = paneCurrentURL(activePane)
        let pane = activePane
        isProcessing = true
        setStatus("EXTRACTING \(entry.name.uppercased())...", processing: true)

        Task {
            let outcome: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let destination = try ArchiveOperations.extract(
                        archive: archiveURL,
                        fileManager: .default
                    )
                    return .success(destination)
                } catch {
                    return .failure(error)
                }
            }.value

            switch outcome {
            case .success(let destination):
                undoStack.record(.removeCreated(items: [.init(url: destination)]))
                loadDirectory(at: directory, pane: pane, selectURL: destination)
                setStatus("EXTRACTED — \(destination.lastPathComponent.uppercased())", processing: false)
            case .failure(let error):
                setStatus("EXTRACT FAILED: \(error.localizedDescription.uppercased())", processing: false)
            }
        }
    }

    func compressSelected(to format: ArchiveFormat) {
        let sources = selectedEntries(for: activePane).map(\.url)
        guard !sources.isEmpty else {
            setStatus("COMPRESS: SELECT ENTRIES FIRST")
            return
        }

        let directory = paneCurrentURL(activePane)
        let pane = activePane
        let label = format == .zip ? "ZIP" : "7Z"
        isProcessing = true
        setStatus("COMPRESSING \(sources.count) ITEM(S) TO \(label)...", processing: true)

        let sourcesSnapshot = sources
        let directorySnapshot = directory
        let formatSnapshot = format

        Task {
            let outcome: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let archiveURL: URL
                    switch formatSnapshot {
                    case .zip:
                        archiveURL = try ArchiveOperations.compressToZip(
                            sources: sourcesSnapshot,
                            in: directorySnapshot,
                            fileManager: .default
                        )
                    case .sevenZip:
                        archiveURL = try ArchiveOperations.compressTo7z(
                            sources: sourcesSnapshot,
                            in: directorySnapshot,
                            fileManager: .default
                        )
                    }
                    return .success(archiveURL)
                } catch {
                    return .failure(error)
                }
            }.value

            switch outcome {
            case .success(let archiveURL):
                undoStack.record(.removeCreated(items: [.init(url: archiveURL)]))
                loadDirectory(at: directorySnapshot, pane: pane, selectURL: archiveURL)
                setStatus("COMPRESSED — \(archiveURL.lastPathComponent.uppercased())", processing: false)
            case .failure(let error):
                setStatus("COMPRESS FAILED: \(error.localizedDescription.uppercased())", processing: false)
            }
        }
    }

    func duplicateSelected() {
        guard hasSelection else {
            setStatus("DUPLICATE: SELECT AN ENTRY FIRST")
            return
        }

        let directory = paneCurrentURL(activePane)
        let sources = selectedEntries.map(\.url)
        let conflicts = FileOperations.conflictingDuplicateSources(sources, in: directory, fileManager: fileManager)
        if let message = FileOperations.conflictMessage(
            for: conflicts,
            in: directory,
            action: "DUPLICATE"
        ) {
            presentConflict(
                kind: .duplicate(sources: sources, directory: directory),
                message: message,
                returnDialog: nil
            )
            return
        }

        performDuplicates(sources: sources, in: directory, conflictResolution: nil)
    }

    private func performDuplicates(
        sources: [URL],
        in directory: URL,
        conflictResolution: ConflictResolution?
    ) {
        let pane = activePane
        let progressVerb = TransferBatchKind.duplicate.progressVerb
        transfers.runTransfer(
            verb: progressVerb,
            total: sources.count,
            onStatus: { [weak self] message, processing in
                self?.setStatus(message, processing: processing)
            }
        ) { token, onProgress in
            TransferCoordinator.duplicate(
                sources: sources,
                in: directory,
                conflictResolution: conflictResolution,
                cancellation: token,
                onProgress: onProgress
            )
        } completion: { [weak self] result in
            guard let self else { return }

            if !result.pairs.isEmpty {
                recordUndoCreated(pairs: result.pairs)
            }
            let destinations = result.destinations
            let selection = Set(destinations.map(\.standardizedFileURL))
            loadDirectory(
                at: directory,
                pane: pane,
                restoreSelection: selection,
                focusURL: destinations.last
            )
            finishTransferStatus(
                successVerb: TransferBatchKind.duplicate.successVerb,
                successCount: destinations.count,
                failureCount: result.failureCount,
                cancelled: result.cancelled
            )
        }
    }

    func requestMoveTo() {
        dismissContextMenu()
        guard hasSelection else {
            setStatus("MOVE: SELECT AN ENTRY FIRST")
            return
        }

        let entries = selectedEntries
        movePickerSourceURLs = entries.map(\.url)
        if entries.count == 1 {
            movePickerSourceName = entries[0].name
        } else {
            movePickerSourceName = "\(entries.count) SELECTED ITEMS"
        }
        movePickerFilterText = ""
        activeDialog = .moveTo
        loadMovePicker(at: paneCurrentURL(activePane))
        setStatus("MOVE TO — SELECT DESTINATION")
    }

    var movePickerPathDisplay: String {
        let components = movePickerURL.standardizedFileURL.path
            .split(separator: "/")
            .map(String.init)
        if components.isEmpty { return "/" }
        return "/ " + components.joined(separator: " / ").uppercased()
    }

    var movePickerDisplayedEntries: [FileEntry] {
        let directories = movePickerEntries
            .filter(\.isDirectory)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let query = movePickerFilterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return directories }
        return directories.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var movePickerCanGoUp: Bool {
        movePickerURL.standardizedFileURL.path != rootURL.standardizedFileURL.path
    }

    var canMoveToPickerLocation: Bool {
        guard !movePickerSourceURLs.isEmpty else { return false }
        guard movePickerURL.standardizedFileURL != trashURL else { return false }
        let clipboard = FileClipboardState(urls: movePickerSourceURLs, operation: .cut)
        return FileOperations.canPaste(clipboard, into: movePickerURL)
    }

    func loadMovePicker(at url: URL) {
        guard isAccessiblePath(url) else {
            setStatus("MOVE: ACCESS DENIED")
            return
        }

        movePickerLoadTask?.cancel()
        movePickerLoadTask = Task {
            let resolved = url.standardizedFileURL
            let entries = await Task.detached(priority: .userInitiated) {
                MovePickerDirectoryLoader.entries(at: resolved)
            }.value

            guard !Task.isCancelled else { return }
            movePickerURL = resolved
            movePickerEntries = entries
        }
    }

    func navigateMovePicker(into entry: FileEntry) {
        guard entry.isDirectory else { return }
        loadMovePicker(at: entry.url)
    }

    func movePickerGoUp() {
        guard movePickerCanGoUp else { return }
        loadMovePicker(at: movePickerURL.deletingLastPathComponent())
    }

    func confirmMoveToDestination() {
        guard canMoveToPickerLocation, !movePickerSourceURLs.isEmpty else {
            setStatus("MOVE: INVALID DESTINATION")
            return
        }

        let sources = movePickerSourceURLs
        let destination = movePickerURL.standardizedFileURL
        let conflicts = sources.filter {
            FileOperations.destinationExists(for: $0, in: destination, fileManager: fileManager)
        }
        if let message = FileOperations.conflictMessage(
            for: conflicts,
            in: destination,
            action: "HANDLE MOVE"
        ) {
            presentConflict(
                kind: .move(sources: sources, destinationDirectory: destination),
                message: message,
                returnDialog: .moveTo
            )
            return
        }

        activeDialog = nil
        clearMovePickerState()
        performMoves(sources: sources, to: destination, conflictResolution: nil)
    }

    private func clearMovePickerState() {
        movePickerLoadTask?.cancel()
        movePickerLoadTask = nil
        movePickerSourceURLs = []
        movePickerSourceName = ""
        movePickerEntries = []
        movePickerFilterText = ""
        movePickerURL = rootURL
    }



    private func copyEntries(_ entries: [FileEntry]) {
        let urls = entries.map(\.url)
        fileClipboard = FileClipboardState(urls: urls, operation: .copy)
        FileOperations.writeToSystemPasteboard(urls: urls)
        setStatus("COPIED \(urls.count) ITEM(S) — PASTE TO TRANSFER")
    }

    private func cutEntries(_ entries: [FileEntry]) {
        let urls = entries.map(\.url)
        fileClipboard = FileClipboardState(urls: urls, operation: .cut)
        FileOperations.clearSystemPasteboard()
        setStatus("CUT \(urls.count) ITEM(S) — PASTE TO MOVE")
    }

    private func clearFileClipboard() {
        fileClipboard = nil
        FileOperations.clearSystemPasteboard()
    }

    private func performMoves(
        sources: [URL],
        to destinationDirectory: URL,
        conflictResolution: ConflictResolution?
    ) {
        guard !sources.isEmpty else { return }

        let sourceSet = Set(sources.map(\.standardizedFileURL))
        let activePaneSnapshot = activePane
        let progressVerb = TransferBatchKind.move.progressVerb
        transfers.runTransfer(
            verb: progressVerb,
            total: sources.count,
            onStatus: { [weak self] message, processing in
                self?.setStatus(message, processing: processing)
            }
        ) { token, onProgress in
            TransferCoordinator.move(
                sources: sources,
                to: destinationDirectory,
                conflictResolution: conflictResolution,
                cancellation: token,
                onProgress: onProgress
            )
        } completion: { [weak self] result in
            guard let self else { return }

            let pairs = result.pairs
            let movedSources = Set(pairs.map { $0.source.standardizedFileURL })

            if !pairs.isEmpty {
                recordUndoMove(pairs: pairs)
            }

            if let clipboard = fileClipboard, clipboard.operation == .cut {
                if result.cancelled {
                    let remaining = clipboard.urls.filter { !movedSources.contains($0.standardizedFileURL) }
                    if remaining.isEmpty {
                        clearFileClipboard()
                    } else if remaining.count != clipboard.urls.count {
                        fileClipboard = FileClipboardState(urls: remaining, operation: .cut)
                    }
                } else if clipboard.urls.allSatisfy({ sourceSet.contains($0.standardizedFileURL) }) {
                    clearFileClipboard()
                }
            }

            if playingURLsIntersect(movedSources) {
                forceStopPreviewPlayback()
            }

            let destinations = pairs.map(\.destination)
            let destinationIsCurrent =
                destinationDirectory.standardizedFileURL
                == paneCurrentURL(activePaneSnapshot).standardizedFileURL
            finishTransferUI(
                results: destinations,
                destinationDirectory: destinationDirectory,
                keepViewingCurrentDirectory: destinationIsCurrent,
                successVerb: "MOVED",
                sourceSet: movedSources,
                failureCount: result.failureCount,
                cancelled: result.cancelled
            )
        }
    }

    func previewSelected() {
        guard canPreviewSelection, let selectedEntry else {
            setStatus("PREVIEW: SELECT ONE PREVIEWABLE FILE")
            return
        }
        schedulePreview(selectedEntry, immediate: true)
    }

    func quickLookSelected() {
        if QuickLookPreviewCoordinator.shared.isPanelVisible {
            QuickLookPreviewCoordinator.shared.close()
            setStatus("QUICK LOOK CLOSED")
            return
        }

        let urls = quickLookCandidateURLs
        guard !urls.isEmpty else {
            if canPreviewSelection {
                previewSelected()
                setStatus("INLINE PREVIEW")
            } else if hasSelection {
                setStatus("QUICK LOOK UNAVAILABLE FOR SELECTION")
            } else {
                setStatus("QUICK LOOK: SELECT A FILE")
            }
            return
        }

        let focus = panePrimarySelectedURL(activePane)?.standardizedFileURL
        let startIndex = focus.flatMap { target in
            urls.firstIndex(where: { $0.standardizedFileURL == target })
        } ?? 0

        QuickLookPreviewCoordinator.shared.show(urls: urls, startingAt: startIndex)
        if urls.count == 1 {
            setStatus("QUICK LOOK — \(urls[0].lastPathComponent.uppercased())")
        } else {
            setStatus("QUICK LOOK — \(urls.count) ITEM(S)")
        }
    }

    private func syncQuickLookToSelection() {
        guard QuickLookPreviewCoordinator.shared.isPanelVisible else { return }
        let urls = quickLookCandidateURLs
        guard !urls.isEmpty else {
            QuickLookPreviewCoordinator.shared.close()
            setStatus("QUICK LOOK CLOSED")
            return
        }
        QuickLookPreviewCoordinator.shared.update(urls: urls, focused: panePrimarySelectedURL(activePane))
    }

    var isAudioPreviewActive: Bool {
        showingPreview && previewAudioURL != nil
    }

    var isVideoPreviewActive: Bool {
        showingPreview && previewVideoURL != nil
    }

    var isDocumentPreviewActive: Bool {
        showingPreview && previewDocumentKind != nil
    }

    var isArchivePreviewActive: Bool {
        showingPreview && previewArchiveURL != nil
    }

    /// Stable identity for the active preview payload — forces view refresh when switching files.
    var previewContentID: String {
        if let url = previewArchiveURL { return "archive:\(url.standardizedFileURL.path)" }
        if let url = previewVideoURL { return "video:\(url.standardizedFileURL.path)" }
        if let url = previewAudioURL { return "audio:\(url.standardizedFileURL.path)" }
        if let url = previewDocumentURL { return "doc:\(url.standardizedFileURL.path)" }
        if previewImage != nil, let url = selectedEntry?.url {
            return "image:\(url.standardizedFileURL.path)"
        }
        if let url = selectedEntry?.url, previewDocumentKind == .plainText {
            return "text:\(url.standardizedFileURL.path)"
        }
        return "none"
    }

    func minimizePreview() {
        guard media.isMediaPlaybackActive else { return }
        media.setPreviewMinimized(true)
        showingPreview = false
        let label = media.previewAudioURL != nil ? "AUDIO" : "VIDEO"
        setStatus("\(label) MINI PLAYER — PLAYBACK CONTINUES")
    }

    func detachMediaPlayer() {
        guard media.isMediaPlaybackActive else { return }
        media.detachPlayer()
        showingPreview = false
        let label = media.previewAudioURL != nil ? "AUDIO" : "VIDEO"
        setStatus("\(label) PLAYER DETACHED")
    }

    func setDetachedPlayerMiniMode(_ mini: Bool) {
        guard media.mediaPlayerDetached else { return }
        guard media.detachedPlayerMiniMode != mini else { return }
        media.setDetachedMiniMode(mini)
        MediaPlayerWindowController.applyLayout(mini: mini)
        setStatus(mini ? "DETACHED MINI PLAYER" : "DETACHED PLAYER EXPANDED")
    }

    func toggleDetachedPlayerMiniMode() {
        setDetachedPlayerMiniMode(!media.detachedPlayerMiniMode)
    }

    func attachMediaPlayer() {
        guard media.mediaPlayerDetached else { return }
        media.attachPlayer()
        if media.isMediaPlaybackActive {
            media.setPreviewMinimized(true)
            showingPreview = false
            setStatus("MEDIA PLAYER DOCKED — MINI PLAYER")
        }
    }

    func expandPreview() {
        guard media.isMediaPlaybackActive else { return }
        media.attachPlayer()
        media.setPreviewMinimized(false)
        showingPreview = true
        setStatus("PREVIEW RESTORED")
    }

    func closePreview() {
        forceStopPreviewPlayback()
        setStatus("PREVIEW CLOSED")
    }

    private func clearPreviewState() {
        media.clearPlaybackPresentation()
        preview.clearDocumentState()
    }

    func canNavigateMediaQueue(offset: Int) -> Bool {
        guard mediaQueueIndex != nil, !mediaQueueEntries.isEmpty else { return false }
        let count = mediaQueuePlaybackOrder.count
        guard count > 1 else { return false }
        let nextPosition = mediaQueuePlaybackPosition + offset
        if mediaQueueRepeatMode == .all {
            return true
        }
        return mediaQueuePlaybackOrder.indices.contains(nextPosition)
    }

    func advanceMediaQueue(offset: Int) {
        guard !mediaQueueEntries.isEmpty else { return }
        let count = mediaQueuePlaybackOrder.count
        guard count > 0 else { return }
        let stayDetached = mediaPlayerDetached
        let stayMinimized = previewMinimized && !stayDetached

        var nextPosition = mediaQueuePlaybackPosition + offset
        if mediaQueueRepeatMode == .all, count > 1 {
            nextPosition = ((nextPosition % count) + count) % count
        } else {
            guard mediaQueuePlaybackOrder.indices.contains(nextPosition) else { return }
        }

        mediaQueuePlaybackPosition = nextPosition
        let entryIndex = mediaQueuePlaybackOrder[nextPosition]
        guard mediaQueueEntries.indices.contains(entryIndex) else { return }
        mediaQueueIndex = entryIndex
        let entry = mediaQueueEntries[entryIndex]
        select(entry)
        preview(entry)
        if stayDetached {
            mediaPlayerDetached = true
            previewMinimized = true
            showingPreview = false
        } else if stayMinimized {
            minimizePreview()
        }
    }

    func advanceMediaQueueIfNeeded() {
        guard mediaQueueAutoAdvance else { return }
        guard mediaQueueIndex != nil, !mediaQueueEntries.isEmpty else { return }

        if mediaQueueRepeatMode == .one {
            audioPlayer.replay()
            return
        }

        let count = mediaQueuePlaybackOrder.count
        guard count > 0 else { return }
        let nextPosition = mediaQueuePlaybackPosition + 1

        if mediaQueuePlaybackOrder.indices.contains(nextPosition) {
            advanceMediaQueue(offset: 1)
            return
        }

        if mediaQueueRepeatMode == .all, count > 1 {
            advanceMediaQueue(offset: -mediaQueuePlaybackPosition)
            return
        }

        setStatus("QUEUE COMPLETE")
    }

    func toggleMediaQueueAutoAdvance() {
        mediaQueueAutoAdvance.toggle()
        MediaQueueSettingsStore.saveAutoAdvance(mediaQueueAutoAdvance)
        if isMediaQueueActive {
            setStatus(mediaQueueStatusMessage)
        }
    }

    func toggleMediaQueueShuffle() {
        mediaQueueShuffleEnabled.toggle()
        MediaQueueSettingsStore.saveShuffleEnabled(mediaQueueShuffleEnabled)
        if let mediaQueueIndex {
            rebuildMediaQueuePlaybackOrder(currentEntryIndex: mediaQueueIndex)
        }
        if isMediaQueueActive {
            setStatus(mediaQueueStatusMessage)
        }
    }

    func cycleMediaQueueRepeatMode() {
        mediaQueueRepeatMode = mediaQueueRepeatMode.next()
        MediaQueueSettingsStore.saveRepeatMode(mediaQueueRepeatMode)
        if isMediaQueueActive {
            setStatus(mediaQueueStatusMessage)
        }
    }

    private func configureMediaQueue(for entry: FileEntry) {
        let built = MediaPlaylistQueue.build(
            for: entry,
            displayedEntries: displayedEntries,
            selectedEntries: selectedEntries
        )
        mediaQueueEntries = built.entries
        mediaQueueScope = built.scope
        rebuildMediaQueuePlaybackOrder(currentEntryIndex: built.index)
    }

    private func rebuildMediaQueuePlaybackOrder(currentEntryIndex: Int) {
        let count = mediaQueueEntries.count
        guard count > 0 else {
            mediaQueuePlaybackOrder = []
            mediaQueuePlaybackPosition = 0
            mediaQueueIndex = nil
            return
        }

        let clampedIndex = min(max(currentEntryIndex, 0), count - 1)
        if mediaQueueShuffleEnabled, count > 1 {
            var remaining = Array(0..<count).filter { $0 != clampedIndex }
            remaining.shuffle()
            mediaQueuePlaybackOrder = [clampedIndex] + remaining
            mediaQueuePlaybackPosition = 0
        } else {
            mediaQueuePlaybackOrder = Array(0..<count)
            mediaQueuePlaybackPosition = clampedIndex
        }
        mediaQueueIndex = clampedIndex
    }

    private var mediaQueueStatusMessage: String {
        guard isMediaQueueActive else { return "" }
        let advance = mediaQueueAutoAdvance ? "AUTO-ADVANCE ON" : "AUTO-ADVANCE OFF"
        let shuffle = mediaQueueShuffleEnabled ? "SHUFFLE ON" : "SHUFFLE OFF"
        let repeatLabel = mediaQueueRepeatMode.label
        return "QUEUE \(mediaQueuePositionLabel) — \(mediaQueueScopeLabel) — \(shuffle) — \(repeatLabel) — \(advance) — ← → / SWIPE"
    }

    func canNavigatePreviewImages(offset: Int) -> Bool {
        guard showingPreview, previewImage != nil, let previewImageIndex else {
            return false
        }
        return imageGalleryEntries.indices.contains(previewImageIndex + offset)
    }

    func previewAdjacentImage(offset: Int) {
        guard let previewImageIndex else { return }
        let nextIndex = previewImageIndex + offset
        guard imageGalleryEntries.indices.contains(nextIndex) else { return }
        preview(imageGalleryEntries[nextIndex])
    }

    private func applySelectionAfterLoad(
        pane: FilePaneID,
        restoreSelection: Set<URL>?,
        focusURL: URL?,
        selectURL: URL?
    ) {
        let available = Set(paneEntries(pane).map { $0.url.standardizedFileURL })

        if let selectURL {
            let target = selectURL.standardizedFileURL
            if available.contains(target) {
                navigation.applySelectionState(
                    FileSelectionState(
                        selectedURLs: [target],
                        primarySelectedURL: target,
                        selectionAnchorURL: target
                    ),
                    pane: pane
                )
                updatePreviewForPrimarySelection(previousURL: nil, pane: pane)
            } else {
                clearSelection(pane: pane)
            }
            return
        }

        if let restoreSelection, !restoreSelection.isEmpty {
            let restored = restoreSelection.intersection(available)
            if restored.isEmpty {
                clearSelection(pane: pane)
            } else {
                let focus = focusURL.flatMap { restored.contains($0) ? $0 : nil } ?? restored.first
                navigation.applySelectionState(
                    FileSelectionState(
                        selectedURLs: restored,
                        primarySelectedURL: focus,
                        selectionAnchorURL: focus
                    ),
                    pane: pane
                )
                updatePreviewForPrimarySelection(previousURL: nil, pane: pane)
            }
            return
        }

        clearSelection(pane: pane)
    }

    private func loadDirectory(
        at url: URL,
        pane: FilePaneID = .primary,
        restoreSelection: Set<URL>? = nil,
        focusURL: URL? = nil,
        selectURL: URL? = nil,
        rescan: Bool = false
    ) {
        navigation.loadDirectory(
            at: url,
            pane: pane,
            restoreSelection: restoreSelection,
            focusURL: focusURL,
            selectURL: selectURL,
            rescan: rescan,
            callbacks: directoryLoadCallbacks
        )
    }

    private var directoryLoadCallbacks: DirectoryLoadCallbacks {
        DirectoryLoadCallbacks(
            showingPreview: { [weak self] in self?.showingPreview ?? false },
            setProcessing: { [weak self] processing in
                self?.isProcessing = processing
            },
            setStatus: { [weak self] message, processing in
                self?.setStatus(message, processing: processing)
            },
            dismissContextMenu: { [weak self] in
                self?.dismissContextMenu()
            },
            applySelection: { [weak self] pane, restore, focus, select in
                self?.applySelectionAfterLoad(
                    pane: pane,
                    restoreSelection: restore,
                    focusURL: focus,
                    selectURL: select
                )
            },
            updateTrashCount: { [weak self] resolved, count in
                guard let self else { return }
                if resolved == self.trashURL {
                    self.trashItemCount = count
                } else {
                    self.refreshTrashItemCount()
                }
            }
        )
    }

    private func createFolder(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/") else {
            setStatus("INVALID DIRECTORY NAME")
            return
        }

        let pane = activePane
        let directory = paneCurrentURL(pane)
        let newURL = directory.appendingPathComponent(name)
        isProcessing = true
        setStatus("CREATING DIRECTORY...", processing: true)

        do {
            try fileManager.createDirectory(at: newURL, withIntermediateDirectories: false)
            loadDirectory(at: directory, pane: pane, selectURL: newURL)
            setStatus("CREATED: \(name.uppercased())")
        } catch {
            setStatus("CREATE FAILED: \(error.localizedDescription.uppercased())")
        }

        isProcessing = false
    }

    private func renameSelected(to rawName: String) {
        guard let selectedEntry else { return }
        let newName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != selectedEntry.name, !newName.contains("/") else {
            setStatus("RENAME CANCELLED — NAME UNCHANGED")
            return
        }

        let pane = activePane
        let directory = paneCurrentURL(pane)
        let sourceURL = selectedEntry.url
        let destination = sourceURL.deletingLastPathComponent().appendingPathComponent(newName)
        isProcessing = true
        setStatus("RENAMING...", processing: true)

        Task {
            let outcome: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    try FileManager.default.moveItem(at: sourceURL, to: destination)
                    return .success(destination)
                } catch {
                    return .failure(error)
                }
            }.value

            switch outcome {
            case .success(let renamedURL):
                loadDirectory(at: directory, pane: pane, selectURL: renamedURL)
                setStatus("RENAMED TO: \(newName.uppercased())", processing: false)
            case .failure(let error):
                setStatus("RENAME FAILED: \(error.localizedDescription.uppercased())", processing: false)
            }
        }
    }

    private func deleteSelected() {
        let entries = selectedEntries
        guard !entries.isEmpty else { return }

        for entry in entries where entry.url.standardizedFileURL.path == rootURL.standardizedFileURL.path {
            setStatus("CANNOT DELETE ROOT DIRECTORY")
            return
        }

        isProcessing = true
        let viewingTrash = isViewingTrash
        if viewingTrash {
            setStatus("DELETING \(entries.count) ITEM(S) FROM TRASH...", processing: true)
        } else {
            setStatus("MOVING \(entries.count) ITEM(S) TO TRASH...", processing: true)
        }

        let pane = activePane
        let directory = paneCurrentURL(pane)
        let trashingActiveSelection = panePrimarySelectedURL(pane).map { url in
            entries.contains { $0.url.standardizedFileURL == url }
        } ?? false
        let entrySnapshots = entries.map { (url: $0.url, name: $0.name) }

        Task {
            struct TrashWorkResult: Sendable {
                var trashedCount = 0
                var failureCount = 0
                var trashedItems: [UndoAction.TrashedItem] = []
                var permanentlyDeletedPaths: Set<String> = []
            }

            let work = await Task.detached(priority: .userInitiated) { () -> TrashWorkResult in
                var result = TrashWorkResult()
                let fm = FileManager.default
                for entry in entrySnapshots {
                    do {
                        if viewingTrash {
                            result.permanentlyDeletedPaths.insert(entry.url.standardizedFileURL.path)
                            try FileOperations.permanentlyDelete(entry.url, fileManager: fm)
                        } else {
                            let trashedURL = try FileOperations.trash(entry.url, fileManager: fm)
                            let originalDirectory = entry.url.deletingLastPathComponent()
                            result.trashedItems.append(.init(
                                originalDirectory: originalDirectory,
                                name: entry.name,
                                trashedURL: trashedURL
                            ))
                        }
                        result.trashedCount += 1
                    } catch {
                        result.failureCount += 1
                    }
                }
                return result
            }.value

            if !viewingTrash, !work.trashedItems.isEmpty {
                for item in work.trashedItems {
                    TrashRestoreRegistry.record(
                        trashedURL: item.trashedURL,
                        originalDirectory: item.originalDirectory,
                        name: item.name
                    )
                }
                undoStack.record(.restoreFromTrash(items: work.trashedItems))
            }

            if viewingTrash, !work.permanentlyDeletedPaths.isEmpty {
                TrashRestoreRegistry.removeAll(withPaths: work.permanentlyDeletedPaths)
            }

            if trashingActiveSelection,
               let selected = selectedEntry(for: pane),
               isPlayingURL(selected.url) {
                forceStopPreviewPlayback()
            }
            loadDirectory(at: directory, pane: pane)
            refreshTrashItemCount()

            if viewingTrash {
                if work.failureCount == 0 {
                    setStatus("DELETED \(work.trashedCount) ITEM(S) FROM TRASH", processing: false)
                } else if work.trashedCount == 0 {
                    setStatus("DELETE FROM TRASH FAILED", processing: false)
                } else {
                    setStatus(
                        "DELETED \(work.trashedCount) ITEM(S) — \(work.failureCount) FAILED",
                        processing: false
                    )
                }
            } else if work.failureCount == 0 {
                setStatus("MOVED \(work.trashedCount) ITEM(S) TO TRASH", processing: false)
            } else if work.trashedCount == 0 {
                setStatus("MOVE TO TRASH FAILED", processing: false)
            } else {
                setStatus(
                    "MOVED \(work.trashedCount) ITEM(S) TO TRASH — \(work.failureCount) FAILED",
                    processing: false
                )
            }
        }
    }

    private func emptyTrash() {
        guard canEmptyTrash else {
            setStatus("TRASH ALREADY EMPTY")
            return
        }

        isProcessing = true
        setStatus("EMPTYING TRASH...", processing: true)

        let removedCount = trashItemCount
        let wasViewingTrash = isViewingTrash

        Task {
            let outcome: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    try TrashDirectoryLoader.empty()
                    return .success(())
                } catch {
                    return .failure(error)
                }
            }.value

            switch outcome {
            case .success:
                if wasViewingTrash {
                    stopPreviewPlayback()
                    loadDirectory(at: trashURL)
                }
                trashItemCount = 0
                TrashRestoreRegistry.clear()
                setStatus("TRASH EMPTIED — \(removedCount) ITEM(S) DELETED", processing: false)
            case .failure(let error):
                setStatus(
                    "EMPTY TRASH FAILED: \(error.localizedDescription.uppercased())",
                    processing: false
                )
            }
        }
    }

    private func refreshTrashItemCount() {
        Task {
            let count = await Task.detached(priority: .utility) {
                TrashDirectoryLoader.itemCount()
            }.value
            trashItemCount = count
        }
    }

    private func launchApplication(_ entry: FileEntry) {
        isProcessing = true
        setStatus("LAUNCHING \(entry.name.uppercased())...", processing: true)
        NSWorkspace.shared.open(entry.url)
        setStatus("LAUNCHED: \(entry.name.uppercased())")
        isProcessing = false
    }

    private func openExternally(_ entry: FileEntry) {
        isProcessing = true
        setStatus("OPENING \(entry.name.uppercased())...", processing: true)
        NSWorkspace.shared.open(entry.url)
        setStatus("OPENED: \(entry.name.uppercased())")
        isProcessing = false
    }

    private func mountAndOpenDiskImage(_ entry: FileEntry) {
        isProcessing = true
        setStatus("MOUNTING \(entry.name.uppercased())...", processing: true)

        Task {
            do {
                let mount = try await DiskImageSupport.open(entry.url)
                DiskImageMountRegistry.record(mount)
                goTo(mount.mountPoint)
                setStatus("MOUNTED — \(mount.mountPoint.lastPathComponent.uppercased())")
            } catch {
                setStatus("MOUNT FAILED — \(error.localizedDescription.uppercased())")
            }
            isProcessing = false
        }
    }

    func ejectMountedVolume() {
        guard let mount = DiskImageMountRegistry.mount(containing: currentURL) else {
            setStatus("EJECT — NO LCARS-MOUNTED VOLUME")
            return
        }

        let destination = mount.imageURL.deletingLastPathComponent()
        let volumeLabel = mount.mountPoint.lastPathComponent.uppercased()
        isProcessing = true
        setStatus("EJECTING \(volumeLabel)...", processing: true)

        Task {
            do {
                try await DiskImageSupport.detach(mountPoint: mount.mountPoint)
                DiskImageMountRegistry.remove(mountPoint: mount.mountPoint)
                if FileManager.default.fileExists(atPath: destination.path) {
                    goTo(destination)
                } else {
                    goTo(URL(fileURLWithPath: "/Volumes", isDirectory: true))
                }
                setStatus("EJECTED — \(volumeLabel)")
            } catch {
                setStatus("EJECT FAILED — \(error.localizedDescription.uppercased())")
            }
            isProcessing = false
        }
    }

    private func stopPreviewPlayback() {
        guard !previewMinimized else { return }
        forceStopPreviewPlayback()
    }

    private func forceStopPreviewPlayback() {
        audioPlayer.stop()
        showingPreview = false
        clearPreviewState()
    }

    private func isPlayingURL(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if previewAudioURL?.standardizedFileURL.path == path { return true }
        if previewVideoURL?.standardizedFileURL.path == path { return true }
        return false
    }

    private func playingURLsIntersect(_ urls: Set<URL>) -> Bool {
        urls.contains { isPlayingURL($0) }
    }

    private func previewArchive(_ entry: FileEntry) {
        guard ArchivePreviewLoader.canPreview(entry.url) else {
            setStatus("ARCHIVE PREVIEW UNAVAILABLE — INSTALL 7Z FOR .7Z FILES (BREW INSTALL SEVENZIP)")
            return
        }

        isProcessing = true
        setStatus("READING ARCHIVE CONTENTS...", processing: true)
        clearPreviewState()
        audioPlayer.stop()

        setPanePrimarySelectedURL(entry.url.standardizedFileURL, pane: activePane)
        previewTitle = entry.name.uppercased()
        previewArchiveURL = entry.url

        let size = ByteCountFormatter.string(
            fromByteCount: Int64(PreviewLoader.fileSize(at: entry.url)),
            countStyle: .file
        )
        previewNote = "ARCHIVE — \(size.uppercased())"
        showingPreview = true
        isProcessing = false

        let archiveURL = entry.url
        Task {
            let listing = await ArchivePreviewLoader.load(from: archiveURL)
            guard previewArchiveURL == archiveURL else { return }
            previewArchiveListing = listing
            previewNote = listing.summaryNote
            if listing.entries.isEmpty {
                setStatus("ARCHIVE PREVIEW FAILED")
            } else {
                setStatus("ARCHIVE LISTING — \(listing.entries.count) ENTR(Y/IES)")
            }
        }
    }

    private func preview(_ entry: FileEntry) {
        // Explicit/immediate loads supersede any in-flight selection debounce.
        preview.beginPreviewRequest()

        if ArchivePreviewLoader.isArchiveFile(entry.url) {
            previewArchive(entry)
            return
        }

        isProcessing = true
        setStatus("LOADING DATA PREVIEW...", processing: true)
        let preserveDetached = mediaPlayerDetached
        let preserveDetachedMini = detachedPlayerMiniMode
        previewMinimized = false
        clearPreviewState()
        mediaPlayerDetached = preserveDetached
        detachedPlayerMiniMode = preserveDetachedMini
        if preserveDetached {
            previewMinimized = true
            if preserveDetachedMini {
                MediaPlayerWindowController.applyLayout(mini: true)
            }
        }

        do {
            guard PreviewLoader.canPreview(entry.url) else {
                audioPlayer.stop()
                throw BrowserError.binaryFile
            }

            setPanePrimarySelectedURL(entry.url.standardizedFileURL, pane: activePane)
            previewTitle = entry.name.uppercased()

            if PreviewLoader.isImageFile(entry.url) {
                audioPlayer.stop()
                let result = try PreviewLoader.loadImage(from: entry.url)
                previewImage = result.image
                previewContent = ""
                previewNote = result.note ?? ""
                previewImageIndex = imageGalleryEntries.firstIndex { $0.url == entry.url }
            } else if PreviewLoader.isVideoFile(entry.url) {
                configureMediaQueue(for: entry)
                previewVideoURL = entry.url
                previewImage = nil
                previewContent = ""
                previewImageIndex = nil
                let size = ByteCountFormatter.string(
                    fromByteCount: Int64(PreviewLoader.fileSize(at: entry.url)),
                    countStyle: .file
                )
                showingPreview = true
                if PreviewLoader.prefersWebKitPlayback(entry.url) {
                    previewNote = "VIDEO — INLINE (\(size.uppercased()))"
                } else {
                    previewNote = "VIDEO — \(size.uppercased())"
                }
                previewNote += FFmpegLocator.isAvailable ? " — \(FFmpegLocator.statusLabel)" : " — FFMPEG NOT INSTALLED (BREW INSTALL FFMPEG)"
                if NetworkVolume.isNetworkURL(entry.url) {
                    previewNote += " — NETWORK VOLUME"
                }
                audioPlayer.loadVideo(url: entry.url)
                Task {
                    let subtitleCount = await Task.detached {
                        SubtitleLoader.discover(for: entry.url).count
                    }.value
                    guard previewVideoURL == entry.url else { return }
                    if subtitleCount > 0 {
                        let note = previewNote + " — SUBS ×\(subtitleCount)"
                        previewNote = note
                    }
                }
            } else if PreviewLoader.isAudioFile(entry.url) {
                configureMediaQueue(for: entry)
                previewAudioURL = entry.url
                previewImage = nil
                previewContent = ""
                previewImageIndex = nil
                let size = ByteCountFormatter.string(
                    fromByteCount: Int64(PreviewLoader.fileSize(at: entry.url)),
                    countStyle: .file
                )
                previewNote = "AUDIO — \(size.uppercased())"
                if !FFmpegLocator.isAvailable {
                    previewNote += " — FFMPEG NOT INSTALLED (NEEDED FOR OGG/OPUS + SOME ARTWORK)"
                }
                if NetworkVolume.isNetworkURL(entry.url) {
                    previewNote += " — NETWORK VOLUME"
                }
                showingPreview = true
                audioPlayer.load(url: entry.url)
            } else if let documentKind = PreviewLoader.documentKind(for: entry.url) {
                audioPlayer.stop()
                previewDocumentURL = entry.url
                previewDocumentKind = documentKind
                previewImage = nil
                previewImageIndex = nil

                let size = ByteCountFormatter.string(
                    fromByteCount: Int64(PreviewLoader.fileSize(at: entry.url)),
                    countStyle: .file
                )

                switch documentKind {
                case .pdf:
                    previewNote = "PDF — \(size.uppercased())"
                case .html:
                    previewNote = "HTML — \(size.uppercased())"
                case .richText:
                    previewAttributedText = try PreviewLoader.loadRichText(from: entry.url)
                    previewNote = "RICH TEXT — \(size.uppercased())"
                case .plainText:
                    break
                }
            } else {
                audioPlayer.stop()
                let result = try PreviewLoader.loadText(from: entry.url)
                previewContent = result.content
                previewDocumentKind = .plainText
                previewImage = nil
                previewNote = result.note ?? ""
                previewImageIndex = nil
            }

            showingPreview = true
            if PreviewLoader.isImageFile(entry.url), imageGalleryEntries.count > 1 {
                setStatus("IMAGE \(previewImagePositionLabel) — SCROLL / ← → / SWIPE")
            } else if PreviewLoader.isVideoFile(entry.url) {
                if isMediaQueueActive {
                    setStatus(mediaQueueStatusMessage)
                } else {
                    setStatus("VIDEO PLAYBACK — USE PLAY / PAUSE")
                }
            } else if PreviewLoader.isAudioFile(entry.url) {
                if isMediaQueueActive {
                    setStatus(mediaQueueStatusMessage)
                } else {
                    setStatus("AUDIO PLAYBACK — USE PLAY / PAUSE")
                }
            } else if previewDocumentKind == .pdf {
                setStatus("PDF PREVIEW — SCROLL TO NAVIGATE")
            } else if previewDocumentKind == .html {
                setStatus("HTML PREVIEW LOADED")
            } else if previewDocumentKind == .richText {
                setStatus("RICH TEXT PREVIEW LOADED")
            } else if previewDocumentKind == .plainText, previewNote.isEmpty {
                setStatus("TEXT PREVIEW LOADED")
            } else if previewNote.isEmpty {
                setStatus("PREVIEW LOADED")
            } else {
                setStatus(previewNote)
            }
        } catch BrowserError.binaryFile {
            setStatus("PREVIEW FAILED: BINARY FILE — USE OPEN")
        } catch BrowserError.unreadableFile {
            setStatus("PREVIEW FAILED: UNABLE TO READ FILE")
        } catch {
            setStatus("PREVIEW FAILED: \(error.localizedDescription.uppercased())")
        }

        isProcessing = false
    }

    private func presentConflict(
        kind: PendingConflictKind,
        message: String,
        returnDialog: BrowserDialog? = nil
    ) {
        transfers.presentConflict(kind: kind, message: message, returnDialog: returnDialog)
        activeDialog = .conflictResolve
    }

    private func finishTransferStatus(
        successVerb: String,
        successCount: Int,
        failureCount: Int,
        cancelled: Bool
    ) {
        if cancelled {
            setStatus("\(successVerb) \(successCount) ITEM(S) — CANCELLED", processing: false)
        } else if failureCount > 0 {
            setStatus("\(successVerb) \(successCount) ITEM(S); \(failureCount) FAILED", processing: false)
        } else if successCount == 0 {
            setStatus("NO ITEMS \(successVerb)", processing: false)
        } else {
            setStatus("\(successVerb) \(successCount) ITEM(S)", processing: false)
        }
    }

    private func finishTransferUI(
        results: [URL],
        destinationDirectory: URL,
        keepViewingCurrentDirectory: Bool,
        successVerb: String,
        sourceSet: Set<URL> = [],
        failureCount: Int = 0,
        cancelled: Bool = false,
        destinationPane: FilePaneID = .primary,
        sourcePane: FilePaneID? = nil
    ) {
        let resultSet = Set(results.map(\.standardizedFileURL))
        let destination = destinationDirectory.standardizedFileURL
        let destPaneURL = paneCurrentURL(destinationPane).standardizedFileURL

        if keepViewingCurrentDirectory || FileOperations.isDescendant(destination, of: destPaneURL) {
            loadDirectory(
                at: destPaneURL,
                pane: destinationPane,
                restoreSelection: resultSet,
                focusURL: results.last
            )
        } else {
            loadDirectory(
                at: destination,
                pane: destinationPane,
                restoreSelection: resultSet,
                focusURL: results.last
            )
        }

        rescanPanesAfterTransfer(
            sources: sourceSet,
            sourcePane: sourcePane,
            destinationPane: destinationPane
        )

        if playingURLsIntersect(sourceSet) {
            forceStopPreviewPlayback()
        }

        if cancelled {
            let line = "\(successVerb) \(results.count) ITEM(S) — CANCELLED"
            transferStatusLine = line
            setStatus(line, processing: false)
        } else if failureCount > 0 {
            setStatus("\(successVerb) \(results.count) ITEM(S); \(failureCount) FAILED", processing: false)
        } else if results.isEmpty {
            setStatus("NO ITEMS \(successVerb)", processing: false)
        } else if transferStatusLine.isEmpty || transferStatusLine.contains("ING ") {
            // Replace in-progress dual-pane line with a settled summary when needed.
            let line = "\(successVerb) \(results.count) ITEM(S)"
            if dualPaneEnabled, let sourcePane, sourcePane != destinationPane {
                recordTransferStatus(
                    from: sourcePane,
                    to: destinationPane,
                    count: results.count,
                    verb: successVerb
                )
                setStatus(transferStatusLine, processing: false)
            } else {
                setStatus(line, processing: false)
            }
        } else {
            setStatus(transferStatusLine, processing: false)
        }
    }

    private func recordUndoMove(pairs: [FileOperations.TransferPair]) {
        let undoPairs = TransferUndoMapping.movedPairs(from: pairs)
        guard !undoPairs.isEmpty else { return }
        undoStack.record(.moveBack(pairs: undoPairs))
    }

    private func recordUndoCreated(pairs: [FileOperations.TransferPair]) {
        let items = TransferUndoMapping.createdItems(from: pairs)
        guard !items.isEmpty else { return }
        undoStack.record(.removeCreated(items: items))
    }

    func performBatchRename() {
        let plans = batchRenamePreview
        guard !plans.isEmpty else {
            setStatus("BATCH RENAME: NO CHANGES TO APPLY")
            return
        }

        isProcessing = true
        setStatus("RENAMING \(plans.count) ITEM(S)...", processing: true)

        let planSnapshots = plans.map { (source: $0.source, destination: $0.destination) }
        let pane = activePane
        let directory = paneCurrentURL(pane)
        let focusURL = plans.last?.destination

        Task {
            let accumulated = await Task.detached(priority: .userInitiated) { () -> (pairs: [UndoAction.MovedPair], failures: Int) in
                var pairs: [UndoAction.MovedPair] = []
                var failures = 0
                let fm = FileManager.default
                for plan in planSnapshots {
                    do {
                        try fm.moveItem(at: plan.source, to: plan.destination)
                        pairs.append(UndoAction.MovedPair(
                            from: plan.source.standardizedFileURL,
                            to: plan.destination.standardizedFileURL
                        ))
                    } catch {
                        failures += 1
                    }
                }
                return (pairs, failures)
            }.value

            if !accumulated.pairs.isEmpty {
                undoStack.record(.moveBack(pairs: accumulated.pairs))
            }

            let selection = Set(planSnapshots.map { $0.destination.standardizedFileURL })
            loadDirectory(
                at: directory,
                pane: pane,
                restoreSelection: selection,
                focusURL: focusURL
            )

            if accumulated.failures > 0 {
                setStatus(
                    "RENAMED \(accumulated.pairs.count) ITEM(S); \(accumulated.failures) FAILED",
                    processing: false
                )
            } else {
                setStatus("RENAMED \(accumulated.pairs.count) ITEM(S)", processing: false)
            }

            batchRenameRequest = BatchRename.Request()
            activeDialog = nil
        }
    }

    func handleDrop(
        providers: [NSItemProvider],
        onto destinationDirectory: URL,
        destinationPane: FilePaneID = .primary,
        sourcePane: FilePaneID? = nil
    ) {
        Task {
            let urls = await FileOperations.urlsFromDropProviders(providers)
            guard !urls.isEmpty else {
                await MainActor.run { setStatus("DROP: NO FILES") }
                return
            }
            await enqueueDrop(
                urls: urls,
                to: destinationDirectory,
                destinationPane: destinationPane,
                sourcePane: sourcePane
            )
        }
    }

    func dragItemProvider(for entry: FileEntry, pane: FilePaneID = .primary) -> NSItemProvider {
        let urls = beginDragSource(for: entry, pane: pane)
        guard let first = urls.first else {
            return NSItemProvider()
        }
        let provider = NSItemProvider(object: first as NSURL)
        for url in urls.dropFirst() {
            provider.registerObject(url as NSURL, visibility: .all)
        }
        return provider
    }

    func beginDragSource(for entry: FileEntry, pane: FilePaneID) -> [URL] {
        noteDragSourcePane(pane)
        return dragURLs(for: entry, pane: pane)
    }

    func noteDragSourcePane(_ pane: FilePaneID) {
        dragSourcePane = pane
    }

    func canDrop(urls: [URL], onto destinationDirectory: URL, copy: Bool) -> Bool {
        guard !urls.isEmpty else { return false }
        let operation: FileClipboardOperation = copy ? .copy : .cut
        let clipboard = FileClipboardState(urls: urls, operation: operation)
        return FileOperations.canPaste(clipboard, into: destinationDirectory)
    }

    @discardableResult
    func handleAppKitDrop(
        urls: [URL],
        onto destinationDirectory: URL,
        destinationPane: FilePaneID,
        sourcePane: FilePaneID? = nil
    ) -> Bool {
        guard !urls.isEmpty else { return false }
        if let sourcePane {
            noteDragSourcePane(sourcePane)
        }
        Task {
            await enqueueDrop(
                urls: urls,
                to: destinationDirectory,
                destinationPane: destinationPane,
                sourcePane: sourcePane ?? dragSourcePane
            )
        }
        return true
    }

    private func enqueueDrop(
        urls: [URL],
        to destinationDirectory: URL,
        destinationPane: FilePaneID,
        sourcePane: FilePaneID?
    ) async {
        let destination = destinationDirectory.standardizedFileURL
        let normalizedURLs = urls.map(\.standardizedFileURL)
        let copy = await MainActor.run { NSEvent.modifierFlags.contains(.option) }
        let resolvedSourcePane = await MainActor.run {
            resolveDropSourcePane(
                explicit: sourcePane,
                urls: normalizedURLs,
                destinationPane: destinationPane
            )
        }

        let operation: FileClipboardOperation = copy ? .copy : .cut
        let clipboard = FileClipboardState(urls: normalizedURLs, operation: operation)
        guard FileOperations.canPaste(clipboard, into: destination) else {
            await MainActor.run { setStatus("DROP: CANNOT TRANSFER HERE", processing: false) }
            return
        }

        let shouldProceed = await MainActor.run {
            !shouldIgnoreDuplicateDrop(urls: normalizedURLs, destination: destination)
        }
        guard shouldProceed else { return }

        await transferDropped(
            urls: normalizedURLs,
            to: destination,
            copy: copy,
            sourcePane: resolvedSourcePane,
            destinationPane: destinationPane
        )
    }

    private func resolveDropSourcePane(
        explicit: FilePaneID?,
        urls: [URL],
        destinationPane: FilePaneID
    ) -> FilePaneID? {
        if let explicit {
            dragSourcePane = explicit
            return explicit
        }
        if let dragSourcePane {
            return dragSourcePane
        }
        guard dualPaneEnabled, let url = urls.first else { return nil }
        if let pane = paneForDirectory(url.deletingLastPathComponent()), pane != destinationPane {
            dragSourcePane = pane
            return pane
        }
        return nil
    }

    private func shouldIgnoreDuplicateDrop(urls: [URL], destination: URL) -> Bool {
        let signature = dropSignature(urls: urls, destination: destination)
        let now = Date()
        if let recentDropSignature,
           recentDropSignature == signature,
           let recentDropTime,
           now.timeIntervalSince(recentDropTime) < 1.0 {
            return true
        }
        recentDropSignature = signature
        recentDropTime = now
        return false
    }

    private func dropSignature(urls: [URL], destination: URL) -> String {
        let paths = urls.map(\.path).sorted().joined(separator: "|")
        return "\(destination.path)::\(paths)"
    }

    func dragURLs(for entry: FileEntry, pane: FilePaneID) -> [URL] {
        let paneSelection = selectedEntries(for: pane)
        if isSelected(entry, in: pane), paneSelection.count > 1 {
            return paneSelection.map(\.url)
        }
        return [entry.url]
    }

    private func performDragDropTransfer(
        sources: [URL],
        to destinationDirectory: URL,
        operation: FileClipboardOperation,
        conflictResolution: ConflictResolution?,
        sourcePane: FilePaneID? = nil,
        destinationPane: FilePaneID = .primary
    ) {
        guard !sources.isEmpty else { return }

        let clipboard = FileClipboardState(urls: sources, operation: operation)
        let sourceSet = Set(sources.map(\.standardizedFileURL))
        let progressVerb = operation == .copy ? "COPYING" : "MOVING"
        var paneStatus: String?
        if let sourcePane, dualPaneEnabled, sourcePane != destinationPane {
            paneStatus = "\(progressVerb) — \(sourcePane.label) → \(destinationPane.label) — 0/\(sources.count)..."
        }
        transfers.runTransfer(
            verb: progressVerb,
            total: sources.count,
            paneStatus: paneStatus,
            onStatus: { [weak self] message, processing in
                self?.setStatus(message, processing: processing)
            }
        ) { token, onProgress in
            TransferCoordinator.paste(
                clipboard: clipboard,
                into: destinationDirectory,
                conflictResolution: conflictResolution,
                cancellation: token,
                onProgress: onProgress
            )
        } completion: { [weak self] result in
            guard let self else { return }

            let pairs = result.pairs
            let destinations = pairs.map(\.destination)
            let movedSources = Set(pairs.map { $0.source.standardizedFileURL })

            if operation == .cut, !pairs.isEmpty {
                recordUndoMove(pairs: pairs)
            } else if !pairs.isEmpty {
                recordUndoCreated(pairs: pairs)
            }

            let destination = destinationDirectory.standardizedFileURL
            let destPaneURL = paneCurrentURL(destinationPane).standardizedFileURL
            let keepViewing = sourceSet.allSatisfy {
                $0.deletingLastPathComponent().standardizedFileURL == destPaneURL
            } && (destination == destPaneURL || FileOperations.isDescendant(destination, of: destPaneURL))

            let successVerb = operation == .copy ? "COPIED" : "MOVED"
            if result.failureCount == 0, !result.cancelled, !destinations.isEmpty {
                recordTransferStatus(
                    from: sourcePane,
                    to: destinationPane,
                    count: destinations.count,
                    verb: successVerb
                )
            }

            finishTransferUI(
                results: destinations,
                destinationDirectory: destinationDirectory,
                keepViewingCurrentDirectory: keepViewing,
                successVerb: successVerb,
                sourceSet: operation == .cut ? movedSources : [],
                failureCount: result.failureCount,
                cancelled: result.cancelled,
                destinationPane: destinationPane,
                sourcePane: sourcePane
            )
        }
    }

    private func transferDropped(
        urls: [URL],
        to destinationDirectory: URL,
        copy: Bool,
        sourcePane: FilePaneID?,
        destinationPane: FilePaneID
    ) async {
        let operation: FileClipboardOperation = copy ? .copy : .cut
        let clipboard = FileClipboardState(urls: urls, operation: operation)

        let conflicts = FileOperations.conflictingSources(
            in: clipboard,
            destinationDirectory: destinationDirectory,
            fileManager: fileManager
        )
        if let message = FileOperations.conflictMessage(
            for: conflicts,
            in: destinationDirectory,
            action: copy ? "COPY" : "MOVE"
        ) {
            await MainActor.run {
                presentConflict(
                    kind: .dragDrop(
                        sources: urls,
                        destinationDirectory: destinationDirectory,
                        operation: operation
                    ),
                    message: message
                )
            }
            return
        }

        await MainActor.run {
            performDragDropTransfer(
                sources: urls,
                to: destinationDirectory,
                operation: operation,
                conflictResolution: nil,
                sourcePane: sourcePane,
                destinationPane: destinationPane
            )
        }
    }

    private func isAccessiblePath(_ url: URL) -> Bool {
        let target = url.standardizedFileURL.path
        return target.hasPrefix("/")
    }

    private func resolvePathInput(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let compact = trimmed.uppercased().filter { !$0.isWhitespace }
        if compact == "TRASH" || compact == "/TRASH" {
            return trashURL
        }

        if trimmed.lowercased().hasPrefix("file:"),
           let url = URL(string: trimmed),
           url.isFileURL {
            return url.standardizedFileURL
        }

        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    }

    func toggleTerminal() {
        showingTerminal.toggle()
        if showingTerminal {
            terminalSyncToken += 1
            setStatus("TERMINAL OPEN — \(terminalPathLabel)")
        } else {
            setStatus("TERMINAL CLOSED")
        }
    }

    func closeTerminal() {
        guard showingTerminal else { return }
        showingTerminal = false
        setStatus("TERMINAL CLOSED")
    }

    func syncTerminalDirectory() {
        guard showingTerminal else { return }
        terminalSyncToken += 1
        setStatus("TERMINAL SYNCED — \(terminalPathLabel)")
    }

    private func setPanePrimarySelectedURL(_ url: URL?, pane: FilePaneID) {
        navigation.setPanePrimarySelectedURL(url, pane: pane)
    }

    func shutdown() {
        LCARSSoundPlayer.shared.stopRedAlertKlaxonLoop()
        // Drop in-memory undo and delete any active replace stashes it owns so they
        // do not remain as permanent hidden files after a normal quit.
        undoStack.clear()
        persistSectorTabs()
        cancelActiveTransfer()
        transfers.resetSession()
        cancelPendingPreview()
        navigation.cancelListingWork()
        transfers.cancelMovePickerLoad()
        media.audioPlayer.stop()
        DiskImageSupport.detachAllSync(DiskImageMountRegistry.allMounts())
        DiskImageMountRegistry.clear()
    }

    func setStatus(_ message: String, processing: Bool = false) {
        let previousEffective = alertMode
        if statusMessage != message { statusMessage = message }
        if isProcessing != processing { isProcessing = processing }

        let transient = LCARSAlertResolver.mode(for: message, processing: processing)
        interfaceSettings.applyTransientMode(transient)
        let newEffective = alertMode

        OperationsLogRecorder.record(
            message: message,
            alertMode: newEffective,
            processing: processing,
            into: &operationsLog
        )

        if newEffective != previousEffective {
            playTransientAlertSound(from: previousEffective, to: newEffective)
        }

        if LCARSAlertResolver.shouldAnnounceVoice(
            message: message,
            mode: newEffective,
            previousMode: previousEffective
        ) {
            LCARSVoiceAnnouncer.shared.announce(LCARSAlertResolver.voiceText(for: message))
        }
    }

    private func playTransientAlertSound(from previous: LCARSAlertMode, to newMode: LCARSAlertMode) {
        guard alertPosture == .nominal else { return }
        switch newMode {
        case .nominal:
            if previous == .yellowAlert {
                LCARSSoundEffect.acknowledgment.play()
            }
        case .yellowAlert:
            LCARSSoundEffect.yellowAlert.play()
        case .redAlert:
            LCARSSoundEffect.redAlert(looping: false).play()
        }
    }

    func playInterfaceTap() {
        LCARSSoundEffect.tap(alert: alertMode).play()
    }
}

enum BrowserError: LocalizedError {
    case accessDenied
    case notADirectory
    case binaryFile
    case fileTooLarge
    case unreadableFile

    var errorDescription: String? {
        switch self {
        case .accessDenied: return "Access denied"
        case .notADirectory: return "Not a directory"
        case .binaryFile: return "Binary file"
        case .fileTooLarge: return "File too large"
        case .unreadableFile: return "Unable to read file"
        }
    }
}