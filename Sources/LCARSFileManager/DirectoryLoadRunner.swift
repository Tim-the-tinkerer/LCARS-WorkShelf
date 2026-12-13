import Foundation

/// Façade hooks for a directory listing load. Listing state lives on
/// `NavigationAndSectorTabCoordinator`; status, trash, preview, and chrome stay on `FileBrowserModel`.
struct DirectoryLoadCallbacks {
    var showingPreview: () -> Bool
    var setProcessing: (Bool) -> Void
    var setStatus: (String, Bool) -> Void
    var dismissContextMenu: () -> Void
    var applySelection: (FilePaneID, Set<URL>?, URL?, URL?) -> Void
    var updateTrashCount: (URL, Int) -> Void
}

enum DirectoryLoadStatusLine {
    static func accessing(rescan: Bool) -> String {
        rescan ? "RESCANNING DIRECTORY..." : "ACCESSING FILE SYSTEM..."
    }

    static func failure(_ message: String) -> String {
        "ERROR: \(message)"
    }

    static func success(
        pane: FilePaneID,
        dualPaneEnabled: Bool,
        isTrash: Bool,
        rescan: Bool,
        fromCache: Bool,
        count: Int
    ) -> String {
        let action = rescan ? "RESCANNED" : (fromCache ? "RESTORED" : "ACCESSED")
        let sectorLabel = dualPaneEnabled ? "\(pane.label) " : ""
        if isTrash {
            return "\(sectorLabel)TRASH \(action) — \(count) ITEM(S)"
        }
        return "\(sectorLabel)DIRECTORY \(action) — \(count) ENTRIES"
    }
}

// MARK: - Directory load runner

extension NavigationAndSectorTabCoordinator {
    func loadDirectory(
        at url: URL,
        pane: FilePaneID,
        restoreSelection: Set<URL>?,
        focusURL: URL?,
        selectURL: URL?,
        rescan: Bool,
        callbacks: DirectoryLoadCallbacks
    ) {
        let standardized = url.standardizedFileURL
        let isCurrentDirectory = standardized == paneCurrentURL(pane).standardizedFileURL

        // Debounce repeated rescans of the directory already on screen (transfer cleanup, etc.).
        // Navigation and first-time loads stay immediate.
        if rescan, isCurrentDirectory {
            pendingDirectoryRescans[pane] = PendingDirectoryLoad(
                url: standardized,
                restoreSelection: restoreSelection,
                focusURL: focusURL,
                selectURL: selectURL,
                rescan: true
            )
            directoryRescanDebounceTasks[pane]?.cancel()
            directoryRescanDebounceTasks[pane] = Task { @MainActor in
                try? await Task.sleep(nanoseconds: Self.directoryRescanDebounceNanoseconds)
                guard !Task.isCancelled else { return }
                guard let pending = pendingDirectoryRescans.removeValue(forKey: pane) else { return }
                directoryRescanDebounceTasks[pane] = nil
                performDirectoryLoad(
                    at: pending.url,
                    pane: pane,
                    restoreSelection: pending.restoreSelection,
                    focusURL: pending.focusURL,
                    selectURL: pending.selectURL,
                    rescan: pending.rescan,
                    callbacks: callbacks
                )
            }
            return
        }

        cancelPendingDirectoryRescan(for: pane)
        performDirectoryLoad(
            at: standardized,
            pane: pane,
            restoreSelection: restoreSelection,
            focusURL: focusURL,
            selectURL: selectURL,
            rescan: rescan,
            callbacks: callbacks
        )
    }

    func performDirectoryLoad(
        at url: URL,
        pane: FilePaneID,
        restoreSelection: Set<URL>?,
        focusURL: URL?,
        selectURL: URL?,
        rescan: Bool,
        callbacks: DirectoryLoadCallbacks
    ) {
        cancelDirectoryLoadTask(for: pane)
        let loadGeneration = nextDirectoryLoadGeneration(for: pane)
        callbacks.dismissContextMenu()
        if pane == activePane {
            cancelPathEditing()
        }

        let includeHidden = showHiddenFiles

        if rescan {
            DirectoryListingCache.invalidate(for: url)
        }

        let isRefreshingCurrentDirectory =
            url.standardizedFileURL == paneCurrentURL(pane).standardizedFileURL
        if !rescan,
           !isRefreshingCurrentDirectory,
           let cached = DirectoryListingCache.cachedResult(for: url, includeHiddenFiles: includeHidden) {
            applyDirectoryListingResult(
                cached,
                pane: pane,
                restoreSelection: restoreSelection,
                focusURL: focusURL,
                selectURL: selectURL,
                rescan: false,
                fromCache: true,
                callbacks: callbacks
            )
            return
        }

        setPaneDirectoryLoading(pane, true)
        if pane == activePane {
            callbacks.setProcessing(true)
            callbacks.setStatus(DirectoryLoadStatusLine.accessing(rescan: rescan), true)
        }

        let requestedURL = url.standardizedFileURL
        let trash = trashURL

        let loadTask = Task { @MainActor in
            // Enumeration + metadata gather in DirectoryListingLoader (Task.detached).
            let result = await DirectoryListingLoader.load(
                at: requestedURL,
                includeHiddenFiles: includeHidden,
                trashURL: trash
            )

            guard !Task.isCancelled else { return }
            guard directoryLoadGeneration(for: pane) == loadGeneration else { return }
            guard result.resolved.standardizedFileURL == requestedURL else { return }

            if result.errorMessage == nil {
                DirectoryListingCache.store(result, for: url, includeHiddenFiles: includeHidden)
            } else {
                DirectoryListingCache.invalidate(for: url)
            }

            applyDirectoryListingResult(
                result,
                pane: pane,
                restoreSelection: restoreSelection,
                focusURL: focusURL,
                selectURL: selectURL,
                rescan: rescan,
                fromCache: false,
                callbacks: callbacks
            )
            setPaneDirectoryLoading(pane, false)
            if pane == activePane {
                callbacks.setProcessing(false)
            }
        }

        setDirectoryLoadTask(loadTask, pane: pane)
    }

    func applyDirectoryListingResult(
        _ result: DirectoryListingResult,
        pane: FilePaneID,
        restoreSelection: Set<URL>?,
        focusURL: URL?,
        selectURL: URL?,
        rescan: Bool,
        fromCache: Bool,
        callbacks: DirectoryLoadCallbacks
    ) {
        if let errorMessage = result.errorMessage {
            applyFailedListing(pane: pane, errorMessage: errorMessage)
            if pane == activePane {
                callbacks.setStatus(DirectoryLoadStatusLine.failure(errorMessage), false)
            }
            return
        }

        applySuccessfulListing(pane: pane, result: result)
        callbacks.applySelection(pane, restoreSelection, focusURL, selectURL)
        callbacks.updateTrashCount(result.resolved, result.entries.count)

        if pane == activePane, !callbacks.showingPreview() {
            callbacks.setStatus(
                DirectoryLoadStatusLine.success(
                    pane: pane,
                    dualPaneEnabled: dualPaneEnabled,
                    isTrash: result.resolved == trashURL,
                    rescan: rescan,
                    fromCache: fromCache,
                    count: result.entries.count
                ),
                false
            )
        }

        if pane == .primary {
            persistSectorTabs()
        }
    }

    private func applyFailedListing(pane: FilePaneID, errorMessage: String) {
        _ = nextSortGeneration(for: pane)
        if pane == .primary {
            entries = []
            sortedEntries = []
            primaryDisplayedEntries = []
            directoryLoadFailed = true
            lastDirectoryError = errorMessage
        } else {
            mutateSecondary { data in
                data.entries = []
                data.sortedEntries = []
                data.displayedEntries = []
                data.directoryLoadFailed = true
                data.lastDirectoryError = errorMessage
            }
        }
    }

    private func applySuccessfulListing(pane: FilePaneID, result: DirectoryListingResult) {
        if pane == .primary {
            entries = result.entries
            directoryLoadFailed = false
            lastDirectoryError = ""
            currentURL = result.resolved
            rebuildSortedEntries(for: .primary)
            SectorTabPaneCache.store(capturePrimaryPaneSnapshot(), for: activeSectorTabID)
        } else {
            mutateSecondary { data in
                data.entries = result.entries
                data.directoryLoadFailed = false
                data.lastDirectoryError = ""
                data.currentURL = result.resolved
            }
            rebuildSortedEntries(for: .secondary)
            captureSecondaryPaneState()
            ListViewSettingsStore.saveSecondaryPaneURL(result.resolved)
        }
    }

    private func cancelDirectoryLoadTask(for pane: FilePaneID) {
        if pane == .primary {
            directoryLoadTask?.cancel()
        } else {
            secondaryDirectoryLoadTask?.cancel()
        }
    }

    private func setDirectoryLoadTask(_ task: Task<Void, Never>?, pane: FilePaneID) {
        if pane == .primary {
            directoryLoadTask = task
        } else {
            secondaryDirectoryLoadTask = task
        }
    }
}
