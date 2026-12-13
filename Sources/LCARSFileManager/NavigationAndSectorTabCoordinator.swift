import AppKit
import Foundation

struct PendingDirectoryLoad {
    let url: URL
    let restoreSelection: Set<URL>?
    let focusURL: URL?
    let selectURL: URL?
    let rescan: Bool
}

/// Panes, sector tabs, path editing, and listing presentation — owned by `FileBrowserModel`.
@MainActor
final class NavigationAndSectorTabCoordinator: ObservableObject {
    let rootURL: URL
    let trashURL: URL

    @Published var currentURL: URL
    @Published var entries: [FileEntry] = []
    @Published var selectedURLs: Set<URL> = []
    @Published var primarySelectedURL: URL?
    var selectionAnchorURL: URL?
    @Published var filterText = ""
    @Published var primaryDirectoryLoading = false
    @Published var secondaryDirectoryLoading = false
    @Published var directoryLoadFailed = false
    @Published var lastDirectoryError = ""
    @Published var sortKey = ListViewSettingsStore.loadSortKey()
    @Published var sortOrder = ListViewSettingsStore.loadSortOrder()
    @Published var showHiddenFiles = ListViewSettingsStore.loadShowHiddenFiles()
    @Published var showThumbnails = ListViewSettingsStore.loadShowThumbnails()
    @Published var dualPaneEnabled = ListViewSettingsStore.loadDualPaneEnabled()
    @Published var activePane: FilePaneID = .primary
    @Published var secondaryPane: FilePaneData
    @Published var sectorTabs: [FileSectorTab] = []
    @Published var activeSectorTabID = UUID()
    @Published var isEditingPath = false
    @Published var pathEditText = ""
    @Published var sortedEntries: [FileEntry] = []
    @Published var primaryDisplayedEntries: [FileEntry] = []

    var directoryLoadTask: Task<Void, Never>?
    var secondaryDirectoryLoadTask: Task<Void, Never>?
    var primaryDirectoryLoadGeneration: UInt64 = 0
    var secondaryDirectoryLoadGeneration: UInt64 = 0
    var sortGenerationPrimary: UInt64 = 0
    var sortGenerationSecondary: UInt64 = 0
    var directoryRescanDebounceTasks: [FilePaneID: Task<Void, Never>] = [:]
    var pendingDirectoryRescans: [FilePaneID: PendingDirectoryLoad] = [:]
    var filterRebuildTasks: [FilePaneID: Task<Void, Never>] = [:]
    var filterRebuildGenerations: [FilePaneID: UInt64] = [.primary: 0, .secondary: 0]

    static let filterDebounceNanoseconds: UInt64 = 120_000_000
    static let filterAsyncThreshold = 2_000
    static let directoryRescanDebounceNanoseconds: UInt64 = 100_000_000

    var activeSectorTab: FileSectorTab {
        sectorTabs.first(where: { $0.id == activeSectorTabID }) ?? sectorTabs[0]
    }

    var canAddSectorTab: Bool {
        sectorTabs.count < SectorTabStore.maxTabs
    }

    var pathDisplay: String {
        pathDisplay(for: activePane)
    }

    init(rootURL: URL, trashURL: URL, home: URL) {
        self.rootURL = rootURL
        self.trashURL = trashURL
        secondaryPane = FilePaneData(
            currentURL: ListViewSettingsStore.loadSecondaryPaneURL(fallback: home)
        )
        let tabState = SectorTabStore.load(fallbackURL: rootURL, trashURL: trashURL)
        sectorTabs = tabState.tabs
        activeSectorTabID = tabState.activeTabID
        let activeTab = tabState.tabs.first(where: { $0.id == tabState.activeTabID }) ?? tabState.tabs[0]
        currentURL = activeTab.currentURL
        filterText = activeTab.filterText
    }

    func isPaneDirectoryLoading(_ pane: FilePaneID) -> Bool {
        pane == .primary ? primaryDirectoryLoading : secondaryDirectoryLoading
    }

    func setPaneDirectoryLoading(_ pane: FilePaneID, _ loading: Bool) {
        switch pane {
        case .primary:
            if primaryDirectoryLoading != loading { primaryDirectoryLoading = loading }
        case .secondary:
            if secondaryDirectoryLoading != loading { secondaryDirectoryLoading = loading }
        }
    }

    func paneCurrentURL(_ pane: FilePaneID) -> URL {
        pane == .primary ? currentURL : secondaryPane.currentURL
    }

    func paneEntries(_ pane: FilePaneID) -> [FileEntry] {
        pane == .primary ? entries : secondaryPane.entries
    }

    func paneSortedEntries(_ pane: FilePaneID) -> [FileEntry] {
        pane == .primary ? sortedEntries : secondaryPane.sortedEntries
    }

    func paneFilterText(_ pane: FilePaneID) -> String {
        pane == .primary ? filterText : secondaryPane.filterText
    }

    func setPaneFilterText(_ text: String, pane: FilePaneID) {
        if pane == .primary {
            filterText = text
        } else {
            mutateSecondary { $0.filterText = text }
        }
        scheduleDisplayedEntriesRebuild(for: pane)
    }

    func displayedEntries(for pane: FilePaneID) -> [FileEntry] {
        pane == .primary ? primaryDisplayedEntries : secondaryPane.displayedEntries
    }

    func paneSelectedURLs(_ pane: FilePaneID) -> Set<URL> {
        pane == .primary ? selectedURLs : secondaryPane.selectedURLs
    }

    func panePrimarySelectedURL(_ pane: FilePaneID) -> URL? {
        pane == .primary ? primarySelectedURL : secondaryPane.primarySelectedURL
    }

    func setPanePrimarySelectedURL(_ url: URL?, pane: FilePaneID) {
        if pane == .primary {
            primarySelectedURL = url
        } else {
            mutateSecondary { $0.primarySelectedURL = url }
        }
    }

    func isViewingTrash(in pane: FilePaneID) -> Bool {
        paneCurrentURL(pane).standardizedFileURL == trashURL
    }

    func canGoUp(in pane: FilePaneID) -> Bool {
        paneCurrentURL(pane).standardizedFileURL.path != rootURL.standardizedFileURL.path
    }

    func pathDisplay(for pane: FilePaneID) -> String {
        if isViewingTrash(in: pane) { return "/ TRASH" }
        let components = paneCurrentURL(pane).standardizedFileURL.path
            .split(separator: "/")
            .map(String.init)
        if components.isEmpty { return "/" }
        return "/ " + components.joined(separator: " / ").uppercased()
    }

    func pathInputValue(for pane: FilePaneID) -> String {
        if isViewingTrash(in: pane) { return "/ TRASH" }
        return paneCurrentURL(pane).standardizedFileURL.path
    }

    func listEmptyState(for pane: FilePaneID) -> LCARSEmptyStateKind {
        let paneEntries = paneEntries(pane)
        let displayed = displayedEntries(for: pane)
        let failed = pane == .primary ? directoryLoadFailed : secondaryPane.directoryLoadFailed
        let error = pane == .primary ? lastDirectoryError : secondaryPane.lastDirectoryError
        let filter = paneFilterText(pane).trimmingCharacters(in: .whitespacesAndNewlines)

        if isPaneDirectoryLoading(pane), paneEntries.isEmpty, !failed { return .scanning }
        if failed { return .loadFailed(error) }
        if !filter.isEmpty { return .noMatches }
        if isViewingTrash(in: pane), paneEntries.isEmpty { return .emptyTrash }
        if paneEntries.isEmpty { return .emptySector }
        if displayed.isEmpty { return .noMatches }
        return .none
    }

    func selectedEntries(for pane: FilePaneID) -> [FileEntry] {
        displayedEntries(for: pane).filter { paneSelectedURLs(pane).contains($0.url.standardizedFileURL) }
    }

    func selectedEntry(for pane: FilePaneID) -> FileEntry? {
        if let url = panePrimarySelectedURL(pane),
           let entry = paneEntries(pane).first(where: { $0.url.standardizedFileURL == url }) {
            return entry
        }
        return selectedEntries(for: pane).first
    }

    func isSelected(_ entry: FileEntry, in pane: FilePaneID) -> Bool {
        paneSelectedURLs(pane).contains(entry.url.standardizedFileURL)
    }

    func selectionState(for pane: FilePaneID) -> FileSelectionState {
        FileSelectionState(
            selectedURLs: paneSelectedURLs(pane),
            primarySelectedURL: panePrimarySelectedURL(pane),
            selectionAnchorURL: pane == .primary ? selectionAnchorURL : secondaryPane.selectionAnchorURL
        )
    }

    func applySelectionState(_ state: FileSelectionState, pane: FilePaneID) {
        if pane == .primary {
            selectedURLs = state.selectedURLs
            primarySelectedURL = state.primarySelectedURL
            selectionAnchorURL = state.selectionAnchorURL
        } else {
            mutateSecondary { data in
                data.selectedURLs = state.selectedURLs
                data.primarySelectedURL = state.primarySelectedURL
                data.selectionAnchorURL = state.selectionAnchorURL
            }
        }
    }

    func clearSelectionState(pane: FilePaneID) {
        applySelectionState(FileSelectionState(), pane: pane)
    }

    /// Applies click / range / toggle selection. Returns the primary URL before the click.
    @discardableResult
    func applyClickSelection(
        _ entry: FileEntry,
        modifiers: NSEvent.ModifierFlags,
        pane: FilePaneID
    ) -> URL? {
        let previousURL = panePrimarySelectedURL(pane)
        let state = FileSelectionLogic.apply(
            state: selectionState(for: pane),
            selecting: entry,
            displayedEntries: displayedEntries(for: pane),
            modifiers: modifiers
        )
        applySelectionState(state, pane: pane)
        return previousURL
    }

    func mutateSecondary(_ update: (inout FilePaneData) -> Void) {
        var data = secondaryPane
        update(&data)
        secondaryPane = data
    }

    func nextSortGeneration(for pane: FilePaneID) -> UInt64 {
        switch pane {
        case .primary:
            sortGenerationPrimary += 1
            return sortGenerationPrimary
        case .secondary:
            sortGenerationSecondary += 1
            return sortGenerationSecondary
        }
    }

    func currentSortGeneration(for pane: FilePaneID) -> UInt64 {
        pane == .primary ? sortGenerationPrimary : sortGenerationSecondary
    }

    func nextDirectoryLoadGeneration(for pane: FilePaneID) -> UInt64 {
        switch pane {
        case .primary:
            primaryDirectoryLoadGeneration += 1
            return primaryDirectoryLoadGeneration
        case .secondary:
            secondaryDirectoryLoadGeneration += 1
            return secondaryDirectoryLoadGeneration
        }
    }

    func directoryLoadGeneration(for pane: FilePaneID) -> UInt64 {
        pane == .primary ? primaryDirectoryLoadGeneration : secondaryDirectoryLoadGeneration
    }

    func applySortedEntries(_ sorted: [FileEntry], pane: FilePaneID) {
        if pane == .primary {
            sortedEntries = sorted
        } else {
            mutateSecondary { $0.sortedEntries = sorted }
        }
        rebuildDisplayedEntries(for: pane)
    }

    func applyDisplayedEntries(_ displayed: [FileEntry], pane: FilePaneID) {
        if pane == .primary {
            primaryDisplayedEntries = displayed
        } else {
            mutateSecondary { $0.displayedEntries = displayed }
        }
    }

    func rebuildSortedEntries(for pane: FilePaneID) {
        let url = paneCurrentURL(pane)
        let rawEntries = paneEntries(pane)
        let includeHidden = showHiddenFiles
        let key = sortKey
        let order = sortOrder

        if let cached = DirectoryListingCache.cachedSortedEntries(
            for: url,
            includeHiddenFiles: includeHidden,
            sortKey: key,
            sortOrder: order,
            entries: rawEntries
        ) {
            applySortedEntries(cached, pane: pane)
            return
        }

        if rawEntries.count <= 96 {
            let sorted = FileEntrySorting.sort(rawEntries, key: key, order: order)
            if !rawEntries.isEmpty {
                DirectoryListingCache.storeSortedEntries(
                    sorted,
                    for: url,
                    includeHiddenFiles: includeHidden,
                    sortKey: key,
                    sortOrder: order,
                    sourceEntries: rawEntries
                )
            }
            applySortedEntries(sorted, pane: pane)
            return
        }

        let generation = nextSortGeneration(for: pane)
        Task {
            let sorted = await Task.detached(priority: .userInitiated) {
                FileEntrySorting.sort(rawEntries, key: key, order: order)
            }.value

            guard currentSortGeneration(for: pane) == generation else { return }
            let stillCurrent = paneEntries(pane).map(\.url.standardizedFileURL.path)
                == rawEntries.map(\.url.standardizedFileURL.path)
            guard stillCurrent else { return }

            DirectoryListingCache.storeSortedEntries(
                sorted,
                for: url,
                includeHiddenFiles: includeHidden,
                sortKey: key,
                sortOrder: order,
                sourceEntries: rawEntries
            )
            applySortedEntries(sorted, pane: pane)
        }
    }

    func rebuildAllSortedEntries() {
        rebuildSortedEntries(for: .primary)
        rebuildSortedEntries(for: .secondary)
    }

    func scheduleDisplayedEntriesRebuild(for pane: FilePaneID) {
        filterRebuildTasks[pane]?.cancel()
        let sortedCount = paneSortedEntries(pane).count
        if sortedCount < Self.filterAsyncThreshold {
            rebuildDisplayedEntries(for: pane)
            return
        }
        filterRebuildTasks[pane] = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.filterDebounceNanoseconds)
            guard !Task.isCancelled else { return }
            rebuildDisplayedEntries(for: pane)
        }
    }

    func rebuildDisplayedEntries(for pane: FilePaneID) {
        let query = paneFilterText(pane).trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = paneSortedEntries(pane)

        if query.isEmpty || sorted.count < Self.filterAsyncThreshold {
            applyDisplayedEntries(query.isEmpty ? sorted : Self.filterEntries(sorted, query: query), pane: pane)
            return
        }

        filterRebuildGenerations[pane, default: 0] += 1
        let generation = filterRebuildGenerations[pane] ?? 0
        let snapshot = sorted
        Task { @MainActor in
            let displayed = await Task.detached(priority: .userInitiated) {
                Self.filterEntries(snapshot, query: query)
            }.value
            guard filterRebuildGenerations[pane] == generation else { return }
            let stillSameQuery =
                paneFilterText(pane).trimmingCharacters(in: .whitespacesAndNewlines) == query
            guard stillSameQuery else { return }
            applyDisplayedEntries(displayed, pane: pane)
        }
    }

    nonisolated static func filterEntries(_ entries: [FileEntry], query: String) -> [FileEntry] {
        entries.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    func applySort(key: FileSortKey) {
        if sortKey == key {
            toggleSortOrder()
            return
        }
        sortKey = key
        sortOrder = key == .name ? .ascending : .descending
        ListViewSettingsStore.saveSortKey(sortKey)
        ListViewSettingsStore.saveSortOrder(sortOrder)
        rebuildAllSortedEntries()
    }

    func toggleSortOrder() {
        sortOrder = sortOrder == .ascending ? .descending : .ascending
        ListViewSettingsStore.saveSortOrder(sortOrder)
        rebuildAllSortedEntries()
    }

    func applyShowHiddenFiles(_ show: Bool) {
        showHiddenFiles = show
        ListViewSettingsStore.saveShowHiddenFiles(show)
    }

    func applyShowThumbnails(_ show: Bool) {
        showThumbnails = show
        ListViewSettingsStore.saveShowThumbnails(show)
    }

    func applyDualPaneEnabled(_ enabled: Bool) {
        dualPaneEnabled = enabled
        ListViewSettingsStore.saveDualPaneEnabled(enabled)
    }

    func captureActiveSectorTabState() {
        guard let index = sectorTabs.firstIndex(where: { $0.id == activeSectorTabID }) else { return }
        var tabs = sectorTabs
        tabs[index].currentURLPath = currentURL.standardizedFileURL.path
        tabs[index].title = FileSectorTab.title(for: currentURL, trashURL: trashURL)
        tabs[index].selectedURLPaths = selectedURLs.map { $0.standardizedFileURL.path }
        tabs[index].primarySelectedURLPath = primarySelectedURL?.standardizedFileURL.path
        tabs[index].selectionAnchorURLPath = selectionAnchorURL?.standardizedFileURL.path
        tabs[index].filterText = filterText
        sectorTabs = tabs
        SectorTabPaneCache.store(capturePrimaryPaneSnapshot(), for: activeSectorTabID)
    }

    func capturePrimaryPaneSnapshot() -> SectorTabPaneSnapshot {
        SectorTabPaneSnapshot(
            currentURL: currentURL,
            entries: entries,
            selectedURLs: selectedURLs,
            primarySelectedURL: primarySelectedURL,
            selectionAnchorURL: selectionAnchorURL,
            filterText: filterText,
            directoryLoadFailed: directoryLoadFailed,
            lastDirectoryError: lastDirectoryError,
            includeHiddenFiles: showHiddenFiles
        )
    }

    func captureSecondaryPaneSnapshot() -> SectorTabPaneSnapshot {
        SectorTabPaneSnapshot(
            currentURL: secondaryPane.currentURL,
            entries: secondaryPane.entries,
            selectedURLs: secondaryPane.selectedURLs,
            primarySelectedURL: secondaryPane.primarySelectedURL,
            selectionAnchorURL: secondaryPane.selectionAnchorURL,
            filterText: secondaryPane.filterText,
            directoryLoadFailed: secondaryPane.directoryLoadFailed,
            lastDirectoryError: secondaryPane.lastDirectoryError,
            includeHiddenFiles: showHiddenFiles
        )
    }

    func captureSecondaryPaneState() {
        guard !secondaryPane.entries.isEmpty, !secondaryPane.directoryLoadFailed else { return }
        SecondaryPaneCache.store(captureSecondaryPaneSnapshot())
        ListViewSettingsStore.saveSecondaryPaneURL(secondaryPane.currentURL)
    }

    @discardableResult
    func restoreSecondaryPaneFromCache() -> Bool {
        guard let snapshot = SecondaryPaneCache.storedSnapshot(),
              SecondaryPaneCache.isValid(snapshot, includeHiddenFiles: showHiddenFiles),
              snapshot.currentURL.standardizedFileURL.path == secondaryPane.currentURL.standardizedFileURL.path else {
            return false
        }
        restoreSecondaryPaneFromSnapshot(snapshot)
        return true
    }

    func restoreSecondaryPaneFromSnapshot(_ snapshot: SectorTabPaneSnapshot) {
        mutateSecondary { data in
            data.currentURL = snapshot.currentURL
            data.entries = snapshot.entries
            data.selectedURLs = snapshot.selectedURLs
            data.primarySelectedURL = snapshot.primarySelectedURL
            data.selectionAnchorURL = snapshot.selectionAnchorURL
            data.filterText = snapshot.filterText
            data.directoryLoadFailed = snapshot.directoryLoadFailed
            data.lastDirectoryError = snapshot.lastDirectoryError
        }
        rebuildSortedEntries(for: .secondary)
    }

    func persistSectorTabs() {
        captureActiveSectorTabState()
        SectorTabStore.save(SectorTabStore.PersistedState(tabs: sectorTabs, activeTabID: activeSectorTabID))
    }

    func beginPathEditing(pathValue: String) {
        pathEditText = pathValue
        isEditingPath = true
    }

    func cancelPathEditing() {
        guard isEditingPath else { return }
        isEditingPath = false
        pathEditText = ""
    }

    func finishPathEditing() -> String? {
        guard isEditingPath else { return nil }
        let text = pathEditText
        isEditingPath = false
        pathEditText = ""
        return text
    }

    func paneForDirectory(_ url: URL) -> FilePaneID? {
        let target = url.standardizedFileURL.path
        let primaryPath = currentURL.standardizedFileURL.path
        let secondaryPath = secondaryPane.currentURL.standardizedFileURL.path
        let primaryMatch = target == primaryPath || target.hasPrefix(primaryPath + "/")
        let secondaryMatch = target == secondaryPath || target.hasPrefix(secondaryPath + "/")
        if primaryMatch, secondaryMatch {
            return primaryPath.count >= secondaryPath.count ? .primary : .secondary
        }
        if primaryMatch { return .primary }
        if secondaryMatch { return .secondary }
        return nil
    }

    func cancelPendingDirectoryRescan(for pane: FilePaneID) {
        directoryRescanDebounceTasks[pane]?.cancel()
        directoryRescanDebounceTasks[pane] = nil
        pendingDirectoryRescans.removeValue(forKey: pane)
    }

    func cancelListingWork() {
        cancelPendingDirectoryRescan(for: .primary)
        cancelPendingDirectoryRescan(for: .secondary)
        directoryLoadTask?.cancel()
        secondaryDirectoryLoadTask?.cancel()
        filterRebuildTasks.values.forEach { $0.cancel() }
        filterRebuildTasks.removeAll()
    }
}
