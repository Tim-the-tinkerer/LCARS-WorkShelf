import AppKit
import SwiftUI
import LCARSControls

/// Pane-scoped file list that only redraws when this pane's listing data changes.
struct EquatablePaneFileList: View, Equatable {
    let pane: FilePaneID
    let showOptionsBar: Bool
    let entries: [FileEntry]
    let selectedURLs: Set<URL>
    let filterText: String
    let isActivePane: Bool
    let isDirectoryLoading: Bool
    let emptyState: LCARSEmptyStateKind
    let showThumbnails: Bool
    let showHiddenFiles: Bool
    let sortKey: FileSortKey
    let sortOrder: FileSortOrder
    let listDensity: ListDensity
    let dualPaneEnabled: Bool
    let rowHeight: CGFloat
    let showSizeColumn: Bool
    let showModifiedColumn: Bool

    static func == (lhs: EquatablePaneFileList, rhs: EquatablePaneFileList) -> Bool {
        lhs.pane == rhs.pane
            && lhs.showOptionsBar == rhs.showOptionsBar
            && lhs.entries == rhs.entries
            && lhs.selectedURLs == rhs.selectedURLs
            && lhs.filterText == rhs.filterText
            && lhs.isActivePane == rhs.isActivePane
            && lhs.isDirectoryLoading == rhs.isDirectoryLoading
            && lhs.emptyState == rhs.emptyState
            && lhs.showThumbnails == rhs.showThumbnails
            && lhs.showHiddenFiles == rhs.showHiddenFiles
            && lhs.sortKey == rhs.sortKey
            && lhs.sortOrder == rhs.sortOrder
            && lhs.listDensity == rhs.listDensity
            && lhs.dualPaneEnabled == rhs.dualPaneEnabled
            && lhs.rowHeight == rhs.rowHeight
            && lhs.showSizeColumn == rhs.showSizeColumn
            && lhs.showModifiedColumn == rhs.showModifiedColumn
    }

    var body: some View {
        FileListView(
            pane: pane,
            showOptionsBar: showOptionsBar,
            entries: entries,
            selectedURLs: selectedURLs,
            filterText: filterText,
            isActivePane: isActivePane,
            isDirectoryLoading: isDirectoryLoading,
            emptyState: emptyState,
            showSizeColumn: showSizeColumn,
            showModifiedColumn: showModifiedColumn,
            rowHeight: rowHeight
        )
    }
}

/// Sector stack + file list for single-pane layouts.
struct EquatableSectorStackPane: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(spacing: 0) {
            LCARSSectorTabBar()
            EquatablePaneFileList(
                pane: .primary,
                showOptionsBar: true,
                entries: navigation.displayedEntries(for: .primary),
                selectedURLs: navigation.paneSelectedURLs(.primary),
                filterText: navigation.paneFilterText(.primary),
                isActivePane: true,
                isDirectoryLoading: navigation.isPaneDirectoryLoading(.primary),
                emptyState: navigation.listEmptyState(for: .primary),
                showThumbnails: navigation.showThumbnails,
                showHiddenFiles: navigation.showHiddenFiles,
                sortKey: navigation.sortKey,
                sortOrder: navigation.sortOrder,
                listDensity: interfaceSettings.listDensity,
                dualPaneEnabled: navigation.dualPaneEnabled,
                rowHeight: metrics.rowHeight,
                showSizeColumn: metrics.showSizeColumn,
                showModifiedColumn: metrics.showModifiedColumn
            )
            .equatable()
        }
    }
}

struct FileListView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsPalette) private var palette
    let pane: FilePaneID
    var showOptionsBar: Bool = true
    var entries: [FileEntry]?
    var selectedURLs: Set<URL>?
    var filterText: String?
    var isActivePane: Bool?
    var isDirectoryLoading: Bool?
    var emptyState: LCARSEmptyStateKind?
    var showSizeColumn: Bool?
    var showModifiedColumn: Bool?
    var rowHeight: CGFloat?

    private var resolvedIsActivePane: Bool { isActivePane ?? (navigation.activePane == pane) }
    private var resolvedShowSizeColumn: Bool { showSizeColumn ?? metrics.showSizeColumn }
    private var resolvedShowModifiedColumn: Bool { showModifiedColumn ?? metrics.showModifiedColumn }
    private var resolvedRowHeight: CGFloat { rowHeight ?? metrics.rowHeight }
    private var resolvedEntries: [FileEntry] { entries ?? navigation.displayedEntries(for: pane) }
    private var resolvedSelectedURLs: Set<URL> { selectedURLs ?? navigation.paneSelectedURLs(pane) }
    private var resolvedEmptyState: LCARSEmptyStateKind { emptyState ?? navigation.listEmptyState(for: pane) }

    private var filterBinding: Binding<String> {
        Binding(
            get: { filterText ?? navigation.paneFilterText(pane) },
            set: { browser.setPaneFilterText($0, pane: pane) }
        )
    }

    var body: some View {
        VStack(spacing: metrics.scaled(4)) {
            HStack(spacing: metrics.scaled(4)) {
                Button("↑") { browser.goUp(pane: pane) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: palette.primary))
                    .disabled(!browser.canGoUp(in: pane))
                    .help("Parent directory")

                Button("↻") { browser.rescanDirectory(pane: pane) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: palette.secondary))
                    .help("Rescan directory")

                TextField("FILTER...", text: filterBinding)
                    .textFieldStyle(.plain)
                    .font(metrics.font(10))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(palette.primary)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .frame(maxWidth: .infinity)
                    .background(Color(white: 0.06))
                    .overlay(
                        Capsule().stroke(palette.primary, lineWidth: 1.5)
                    )
            }

            if showOptionsBar {
                FileListViewOptionsBar()
            }

            VStack(spacing: 0) {
                FileListHeaderRow(
                    pane: pane,
                    showSizeColumn: resolvedShowSizeColumn,
                    showModifiedColumn: resolvedShowModifiedColumn
                )

                if resolvedEntries.isEmpty {
                    LCARSEmptyStateView(kind: resolvedEmptyState)
                        .directoryFileDrop(pane: pane)
                } else {
                    EquatableFileTable(
                        entries: resolvedEntries,
                        selectedURLs: resolvedSelectedURLs,
                        showThumbnails: navigation.showThumbnails,
                        showSizeColumn: resolvedShowSizeColumn,
                        showModifiedColumn: resolvedShowModifiedColumn,
                        rowHeight: resolvedRowHeight,
                        pane: pane,
                        onSelect: { browser.select($0, modifiers: $1, pane: pane) },
                        onActivate: { browser.activate($0, pane: pane) },
                        onOpenInNewTab: { browser.activate($0, pane: pane, openInNewTab: true) },
                        onRightClick: { browser.showFileContextMenu(for: $0, at: $1, pane: pane) },
                        onBackgroundRightClick: { browser.showDirectoryContextMenu(at: $0, pane: pane) }
                    )
                    .equatable()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LCARS.panel)
            .clipShape(LCARSLeftPanelShape(radius: metrics.cornerRadius))
            .overlay(
                LCARSLeftPanelShape(radius: metrics.cornerRadius)
                    .stroke(
                        navigation.dualPaneEnabled
                            ? LCARS.dim.opacity(0.35)
                            : (resolvedIsActivePane ? palette.activeBorder : LCARS.dim.opacity(0.5)),
                        lineWidth: navigation.dualPaneEnabled ? 1 : (resolvedIsActivePane ? 2 : 1)
                    )
            )
            .directoryFileDrop(pane: pane)
        }
        .padding(.trailing, navigation.dualPaneEnabled ? metrics.scaled(4) : metrics.scaled(8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Skips SwiftUI updates when only unrelated browser state changes (e.g. status line).
private struct EquatableFileTable: View, Equatable {
    let entries: [FileEntry]
    let selectedURLs: Set<URL>
    let showThumbnails: Bool
    let showSizeColumn: Bool
    let showModifiedColumn: Bool
    let rowHeight: CGFloat
    let pane: FilePaneID
    let onSelect: (FileEntry, NSEvent.ModifierFlags) -> Void
    let onActivate: (FileEntry) -> Void
    let onOpenInNewTab: (FileEntry) -> Void
    let onRightClick: (FileEntry, CGPoint) -> Void
    let onBackgroundRightClick: (CGPoint) -> Void

    static func == (lhs: EquatableFileTable, rhs: EquatableFileTable) -> Bool {
        lhs.entries == rhs.entries
            && lhs.selectedURLs == rhs.selectedURLs
            && lhs.showThumbnails == rhs.showThumbnails
            && lhs.showSizeColumn == rhs.showSizeColumn
            && lhs.showModifiedColumn == rhs.showModifiedColumn
            && lhs.rowHeight == rhs.rowHeight
            && lhs.pane == rhs.pane
    }

    var body: some View {
        NativeFileTableView(
            entries: entries,
            selectedURLs: selectedURLs,
            showThumbnails: showThumbnails,
            showSizeColumn: showSizeColumn,
            showModifiedColumn: showModifiedColumn,
            rowHeight: rowHeight,
            onSelect: onSelect,
            pane: pane,
            onActivate: onActivate,
            onOpenInNewTab: onOpenInNewTab,
            onRightClick: onRightClick,
            onBackgroundRightClick: onBackgroundRightClick
        )
        .id(pane)
    }
}

private struct FileListViewOptionsBar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsPalette) private var palette

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            LCARSSegmentControl(
                label: "SORT",
                options: FileSortKey.allCases.map(\.rawValue),
                selection: navigation.sortKey.rawValue,
                activeColor: palette.primary,
                inactiveColor: palette.highlight
            ) { label in
                if let key = FileSortKey(rawValue: label) {
                    browser.applySort(key: key)
                }
            }

            Button(navigation.sortOrder.indicator) { browser.toggleSortOrder() }
                .buttonStyle(LCARSToolbarButtonStyle(color: palette.secondary))
                .help("Toggle sort direction")

            LCARSSegmentControl(
                label: "DENSITY",
                options: ListDensity.allCases.map(\.rawValue),
                selection: interfaceSettings.listDensity.rawValue,
                activeColor: LCARSColors.blue,
                inactiveColor: LCARSColors.lavender
            ) { label in
                if let density = ListDensity(rawValue: label) {
                    browser.setListDensity(density)
                }
            }

            Button(navigation.showHiddenFiles ? "HIDDEN ✓" : "HIDDEN") {
                browser.toggleShowHiddenFiles()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: navigation.showHiddenFiles ? LCARSColors.cyan : LCARS.dim))
            .help("Show hidden files (⌘⇧.)")

            Button(navigation.showThumbnails ? "THUMB ✓" : "THUMB") {
                browser.toggleShowThumbnails()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: navigation.showThumbnails ? LCARSColors.salmon : LCARS.dim))
            .help("Show icon column in file list")

            Button(navigation.dualPaneEnabled ? "DUAL ✓" : "DUAL") {
                browser.toggleDualPane()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: navigation.dualPaneEnabled ? LCARSColors.cyan : LCARS.dim))
            .help("Show primary and secondary sectors side by side")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct FileListHeaderRow: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsPalette) private var palette
    let pane: FilePaneID
    let showSizeColumn: Bool
    let showModifiedColumn: Bool

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Text(navigation.showThumbnails ? "THUMB" : "")
                .frame(width: navigation.showThumbnails ? metrics.thumbnailColumnWidth : metrics.iconColumnWidth)

            sortableHeader("NAME", key: .name)
                .frame(maxWidth: .infinity, alignment: .leading)

            if showSizeColumn {
                sortableHeader("SIZE", key: .size)
                    .frame(width: metrics.sizeColumnWidth, alignment: .trailing)
            }

            if showModifiedColumn {
                sortableHeader("MODIFIED", key: .date)
                    .frame(width: metrics.modifiedColumnWidth, alignment: .trailing)
            }
        }
        .font(metrics.font(8, weight: .bold))
        .tracking(0.8)
        .foregroundStyle(.black)
        .padding(.horizontal, metrics.scaled(10))
        .frame(height: metrics.rowHeight)
        .background(palette.listHeader)
    }

    private func sortableHeader(_ title: String, key: FileSortKey) -> some View {
        let isActive = navigation.sortKey == key
        let label = isActive ? "\(title) \(navigation.sortOrder.indicator)" : title
        return Button(label) { browser.applySort(key: key) }
            .buttonStyle(.plain)
            .foregroundStyle(.black)
    }
}