import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// High-performance AppKit table for large directories (replaces per-row SwiftUI NSViews).
struct NativeFileTableView: NSViewRepresentable {
    @EnvironmentObject private var browser: FileBrowserModel
    let entries: [FileEntry]
    let selectedURLs: Set<URL>
    let showThumbnails: Bool
    let showSizeColumn: Bool
    let showModifiedColumn: Bool
    let rowHeight: CGFloat
    let onSelect: (FileEntry, NSEvent.ModifierFlags) -> Void
    let pane: FilePaneID
    let onActivate: (FileEntry) -> Void
    let onOpenInNewTab: (FileEntry) -> Void
    let onRightClick: (FileEntry, CGPoint) -> Void
    let onBackgroundRightClick: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self, browser: browser)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = LCARSFileScrollView()
        scrollView.coordinator = context.coordinator
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let tableView = LCARSFileTableView()
        tableView.coordinator = context.coordinator
        tableView.headerView = nil
        tableView.rowHeight = rowHeight
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .none
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.usesStaticContents = true
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy], forLocal: false)
        tableView.registerForDraggedTypes(Self.draggedTypes)

        tableView.sourcePaneID = pane
        context.coordinator.tableView = tableView
        context.coordinator.scrollView = scrollView
        context.coordinator.rebuildColumns()

        tableView.autoresizingMask = [.width, .height]
        scrollView.autoresizesSubviews = true
        scrollView.registerForDraggedTypes(Self.draggedTypes)
        scrollView.documentView = tableView

        // Restore scroll after the first layout pass (document size is known then).
        context.coordinator.scheduleScrollRestore()
        return scrollView
    }

    private static let draggedTypes: [NSPasteboard.PasteboardType] = [
        .fileURL,
        NSPasteboard.PasteboardType(UTType.fileURL.identifier),
    ]

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.browser = browser
        // Skip entry equality / reload work while the window is interactively resizing.
        // ContentView also unmounts the table during live resize; this is a safety net.
        guard !LiveResizeGate.isActive else { return }
        context.coordinator.tableView?.sourcePaneID = pane
        context.coordinator.rebuildColumnsIfNeeded()
        context.coordinator.applyUpdatesIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        struct RowPresentation: Equatable {
            let entry: FileEntry
            let rowKey: String
            let name: String
            let sizeText: String
            let modifiedText: String
            let isDirectoryStyle: Bool
            let textColor: NSColor
        }

        var parent: NativeFileTableView
        var browser: FileBrowserModel
        weak var tableView: LCARSFileTableView?
        weak var scrollView: LCARSFileScrollView?
        private var columnSignature = ""
        private var isSyncingSelection = false
        private var cachedEntries: [FileEntry] = []
        private var cachedSelection: Set<URL> = []
        private var cachedRowHeight: CGFloat = 0
        private var cachedShowThumbnails = false
        private var rowPresentations: [RowPresentation] = []
        private var configuredCellKeys: [ObjectIdentifier: String] = [:]
        private var thumbnailTasks: [URL: Task<Void, Never>] = [:]
        private var iconPrewarmTask: Task<Void, Never>?
        private var needsInitialReload = true
        private var thumbColumnIndex = -1

        private static let hiddenTextColor = NSColor(calibratedWhite: 0.45, alpha: 1)
        private static let appTextColor = NSColor(calibratedRed: 0.55, green: 0.85, blue: 1, alpha: 1)
        private static let directoryTextColor = NSColor(calibratedRed: 1, green: 0.72, blue: 0.2, alpha: 1)
        private static let fileTextColor = NSColor(calibratedRed: 1, green: 0.82, blue: 0.65, alpha: 1)
        private static let detailTextColor = NSColor(calibratedWhite: 0.55, alpha: 1)

        private static let selectedHiddenTextColor = NSColor(calibratedWhite: 0.78, alpha: 1)
        private static let selectedAppTextColor = NSColor(calibratedRed: 0.78, green: 0.98, blue: 1, alpha: 1)
        private static let selectedDirectoryTextColor = NSColor(calibratedRed: 1, green: 0.96, blue: 0.42, alpha: 1)
        private static let selectedFileTextColor = NSColor(calibratedRed: 1, green: 0.92, blue: 0.72, alpha: 1)
        private static let selectedDetailTextColor = NSColor(calibratedRed: 1, green: 0.86, blue: 0.52, alpha: 1)

        init(parent: NativeFileTableView, browser: FileBrowserModel) {
            self.parent = parent
            self.browser = browser
            cachedEntries = parent.entries
            cachedSelection = parent.selectedURLs
            cachedRowHeight = parent.rowHeight
            cachedShowThumbnails = parent.showThumbnails
            FileThumbnailLoader.configureCaches()
            super.init()
            rebuildRowPresentations()
        }

        func rebuildColumns() {
            guard let tableView else { return }
            tableView.tableColumns.forEach { tableView.removeTableColumn($0) }
            thumbColumnIndex = -1

            if parent.showThumbnails {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("thumb"))
                column.width = max(28, parent.rowHeight)
                column.minWidth = 24
                column.maxWidth = 40
                column.resizingMask = []
                tableView.addTableColumn(column)
                thumbColumnIndex = tableView.tableColumns.count - 1
            }

            let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
            nameColumn.minWidth = 120
            nameColumn.resizingMask = .autoresizingMask
            tableView.addTableColumn(nameColumn)

            if parent.showSizeColumn {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
                column.width = 64
                column.minWidth = 48
                column.maxWidth = 88
                column.resizingMask = []
                tableView.addTableColumn(column)
            }

            if parent.showModifiedColumn {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("modified"))
                column.width = 96
                column.minWidth = 72
                column.maxWidth = 130
                column.resizingMask = []
                tableView.addTableColumn(column)
            }

            columnSignature = columnLayoutSignature
            configuredCellKeys.removeAll(keepingCapacity: true)
            needsInitialReload = true
        }

        func rebuildColumnsIfNeeded() {
            guard columnSignature != columnLayoutSignature else { return }
            rebuildColumns()
        }

        private var columnLayoutSignature: String {
            "\(parent.showThumbnails)|\(parent.showSizeColumn)|\(parent.showModifiedColumn)|\(parent.rowHeight)"
        }

        func applyUpdatesIfNeeded() {
            guard let tableView else { return }

            // Cheap listing identity: count + endpoint paths/mtimes before full array Equatable.
            let entriesChanged = listingIdentityChanged()
            let selectionChanged = parent.selectedURLs != cachedSelection
            let rowHeightChanged = parent.rowHeight != cachedRowHeight

            if needsInitialReload || entriesChanged {
                needsInitialReload = false
                cachedEntries = parent.entries
                rebuildRowPresentations()
                configuredCellKeys.removeAll(keepingCapacity: true)
                if entriesChanged {
                    cancelThumbnailTasks()
                    scheduleIconPrewarm(visibleOnly: false)
                }
                tableView.usesStaticContents = true
                tableView.reloadData()
                if entriesChanged {
                    scheduleScrollRestore()
                }
            }

            if parent.showThumbnails != cachedShowThumbnails {
                cachedShowThumbnails = parent.showThumbnails
                if !parent.showThumbnails {
                    cancelThumbnailTasks()
                } else {
                    scheduleIconPrewarm(visibleOnly: true)
                }
            }

            if rowHeightChanged {
                let previous = cachedRowHeight
                cachedRowHeight = parent.rowHeight
                tableView.rowHeight = parent.rowHeight
                // Skip mass height invalidation for sub-pixel / 1pt noise (expensive on large dirs).
                if abs(parent.rowHeight - previous) >= 1, !parent.entries.isEmpty {
                    tableView.noteHeightOfRows(withIndexesChanged: IndexSet(0 ..< parent.entries.count))
                }
            }

            if selectionChanged {
                cachedSelection = parent.selectedURLs
                syncSelection()
                refreshVisibleRowSelection()
                refreshVisibleCellStyles()
            }
        }

        func handleScrollActivity() {
            captureScrollAnchor()
            refreshVisibleThumbnailsAfterScroll()
            scheduleIconPrewarm(visibleOnly: true)
        }

        func captureScrollAnchor() {
            guard let tableView, let scrollView else { return }
            FileListScrollMemory.capture(pane: parent.pane, tableView: tableView, scrollView: scrollView)
        }

        func scheduleScrollRestore() {
            Task { @MainActor in
                // Wait one turn so Auto Layout sizes the document view.
                await Task.yield()
                guard let tableView, let scrollView else { return }
                FileListScrollMemory.restore(pane: parent.pane, tableView: tableView, scrollView: scrollView)
                scheduleIconPrewarm(visibleOnly: true)
            }
        }

        private func listingIdentityChanged() -> Bool {
            let next = parent.entries
            let previous = cachedEntries
            guard next.count == previous.count else { return true }
            guard !next.isEmpty else { return false }
            // Full path walk is still O(n) but avoids comparing size/name strings when stable.
            for index in next.indices {
                let a = next[index]
                let b = previous[index]
                if a.url != b.url || a.modified != b.modified || a.size != b.size {
                    return true
                }
            }
            return false
        }

        private func rebuildRowPresentations() {
            rowPresentations = parent.entries.map { entry in
                RowPresentation(
                    entry: entry,
                    rowKey: "\(entry.url.standardizedFileURL.path)|\(entry.modified.timeIntervalSince1970)",
                    name: entry.name.uppercased(),
                    sizeText: entry.sizeLabel.uppercased(),
                    modifiedText: entry.modifiedLabel,
                    isDirectoryStyle: entry.isDirectory || entry.isApplicationBundle,
                    textColor: textColor(for: entry)
                )
            }
        }

        private func scheduleIconPrewarm(visibleOnly: Bool = false) {
            guard parent.showThumbnails else { return }
            iconPrewarmTask?.cancel()
            let pointSize = parent.rowHeight - 4
            let entries: [FileEntry]
            if visibleOnly, let tableView {
                let visible = tableView.rows(in: tableView.visibleRect)
                let start = max(0, visible.location - 12)
                let end = min(parent.entries.count, visible.location + max(visible.length, 1) + 24)
                guard start < end else { return }
                entries = Array(parent.entries[start..<end])
            } else if let tableView, tableView.visibleRect.height > 1 {
                let visible = tableView.rows(in: tableView.visibleRect)
                let start = max(0, visible.location - 8)
                let end = min(parent.entries.count, visible.location + max(visible.length, 1) + 32)
                entries = start < end ? Array(parent.entries[start..<end]) : Array(parent.entries.prefix(48))
            } else {
                // Table not laid out yet — warm a small head of the listing only.
                entries = Array(parent.entries.prefix(48))
            }
            iconPrewarmTask = Task { @MainActor in
                FileThumbnailLoader.prewarmWorkspaceIcons(
                    for: entries,
                    pointSize: pointSize,
                    limit: entries.count
                )
            }
        }

        func syncSelection() {
            guard let tableView else { return }
            isSyncingSelection = true
            defer { isSyncingSelection = false }
            let selected = Set(parent.selectedURLs.map { $0.standardizedFileURL })
            applySelectionIndexes(selected, to: tableView)
        }

        func syncSelectionFromBrowser() {
            guard let tableView else { return }
            isSyncingSelection = true
            defer { isSyncingSelection = false }
            let selected = Set(browser.paneSelectedURLs(parent.pane).map { $0.standardizedFileURL })
            applySelectionIndexes(selected, to: tableView)
        }

        private func applySelectionIndexes(_ selected: Set<URL>, to tableView: NSTableView) {
            var indexes = IndexSet()
            for (index, entry) in parent.entries.enumerated() where selected.contains(entry.url.standardizedFileURL) {
                indexes.insert(index)
            }
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        }

        func validateDropFromScrollView(_ info: NSDraggingInfo, row: Int) -> NSDragOperation {
            guard let tableView else { return [] }
            return self.tableView(
                tableView,
                validateDrop: info,
                proposedRow: row,
                proposedDropOperation: .on
            )
        }

        @discardableResult
        func acceptDropFromScrollView(_ info: NSDraggingInfo, row: Int) -> Bool {
            guard let tableView else { return false }
            return self.tableView(
                tableView,
                acceptDrop: info,
                row: row,
                dropOperation: .on
            )
        }

        private func refreshVisibleRowSelection() {
            guard let tableView else { return }
            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.length > 0 else { return }
            let range = visible.location ..< NSMaxRange(visible)
            for row in range {
                guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) as? LCARSFileTableRowView else {
                    continue
                }
                let selected = isRowSelected(row)
                if rowView.isRowSelected != selected {
                    rowView.isRowSelected = selected
                    rowView.needsDisplay = true
                }
            }
        }

        private func refreshVisibleCellStyles() {
            guard let tableView else { return }
            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.length > 0 else { return }
            for row in visible.location ..< NSMaxRange(visible) {
                applyCellStyles(for: row, in: tableView)
            }
        }

        private func isRowSelected(_ row: Int) -> Bool {
            guard rowPresentations.indices.contains(row) else { return false }
            return parent.selectedURLs.contains(rowPresentations[row].entry.url.standardizedFileURL)
        }

        private func applyCellStyles(for row: Int, in tableView: NSTableView) {
            guard rowPresentations.indices.contains(row) else { return }
            let rowData = rowPresentations[row]
            let selected = isRowSelected(row)

            for (columnIndex, column) in tableView.tableColumns.enumerated() {
                guard let cell = tableView.view(
                    atColumn: columnIndex,
                    row: row,
                    makeIfNecessary: false
                ) as? NSTableCellView else { continue }

                switch column.identifier.rawValue {
                case "name":
                    styleNameField(cell.textField, rowData: rowData, selected: selected)
                case "size", "modified":
                    styleDetailField(cell.textField, selected: selected)
                default:
                    break
                }
            }
        }

        func entry(at row: Int) -> FileEntry? {
            guard rowPresentations.indices.contains(row) else { return nil }
            return rowPresentations[row].entry
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rowPresentations.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            parent.rowHeight
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rowPresentations.indices.contains(row),
                  let columnID = tableColumn?.identifier.rawValue else { return nil }
            let rowData = rowPresentations[row]

            switch columnID {
            case "thumb":
                let cellID = NSUserInterfaceItemIdentifier("thumbCell")
                let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
                    let view = NSTableCellView()
                    view.identifier = cellID
                    let imageView = NSImageView()
                    imageView.imageScaling = .scaleProportionallyUpOrDown
                    imageView.translatesAutoresizingMaskIntoConstraints = false
                    view.addSubview(imageView)
                    view.imageView = imageView
                    NSLayoutConstraint.activate([
                        imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
                        imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -2),
                        imageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
                        imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
                    ])
                    return view
                }()
                if shouldReuse(cell, rowKey: rowData.rowKey, columnID: columnID, row: row) {
                    return cell
                }
                if parent.showThumbnails {
                    let pointSize = parent.rowHeight - 4
                    cell.imageView?.image = FileThumbnailLoader.workspaceIcon(for: rowData.entry.url, pointSize: pointSize)
                    loadRichThumbnailIfNeeded(for: rowData.entry, cell: cell, row: row, pointSize: pointSize)
                } else {
                    cell.imageView?.image = nil
                }
                markConfigured(cell, rowKey: rowData.rowKey, columnID: columnID, row: row)
                return cell

            case "name":
                let cellID = NSUserInterfaceItemIdentifier("nameCell")
                let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
                    let view = NSTableCellView()
                    view.identifier = cellID
                    let field = NSTextField(labelWithString: "")
                    field.lineBreakMode = .byTruncatingMiddle
                    field.translatesAutoresizingMaskIntoConstraints = false
                    view.addSubview(field)
                    view.textField = field
                    NSLayoutConstraint.activate([
                        field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
                        field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                        field.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                    ])
                    return view
                }()
                if shouldReuse(cell, rowKey: rowData.rowKey, columnID: columnID, row: row) {
                    return cell
                }
                cell.textField?.stringValue = rowData.name
                cell.textField?.font = nameFont(bold: rowData.isDirectoryStyle, selected: isRowSelected(row))
                styleNameField(cell.textField, rowData: rowData, selected: isRowSelected(row))
                markConfigured(cell, rowKey: rowData.rowKey, columnID: columnID, row: row)
                return cell

            case "size":
                let cellID = NSUserInterfaceItemIdentifier("sizeCell")
                let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
                    let view = NSTableCellView()
                    view.identifier = cellID
                    let field = NSTextField(labelWithString: "")
                    field.alignment = .right
                    field.translatesAutoresizingMaskIntoConstraints = false
                    view.addSubview(field)
                    view.textField = field
                    NSLayoutConstraint.activate([
                        field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
                        field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                        field.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                    ])
                    return view
                }()
                if shouldReuse(cell, rowKey: rowData.rowKey, columnID: columnID, row: row) {
                    return cell
                }
                cell.textField?.stringValue = rowData.sizeText
                styleDetailField(cell.textField, selected: isRowSelected(row))
                markConfigured(cell, rowKey: rowData.rowKey, columnID: columnID, row: row)
                return cell

            case "modified":
                let cellID = NSUserInterfaceItemIdentifier("modifiedCell")
                let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
                    let view = NSTableCellView()
                    view.identifier = cellID
                    let field = NSTextField(labelWithString: "")
                    field.alignment = .right
                    field.translatesAutoresizingMaskIntoConstraints = false
                    view.addSubview(field)
                    view.textField = field
                    NSLayoutConstraint.activate([
                        field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
                        field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                        field.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                    ])
                    return view
                }()
                if shouldReuse(cell, rowKey: rowData.rowKey, columnID: columnID, row: row) {
                    return cell
                }
                cell.textField?.stringValue = rowData.modifiedText
                styleDetailField(cell.textField, selected: isRowSelected(row))
                markConfigured(cell, rowKey: rowData.rowKey, columnID: columnID, row: row)
                return cell

            default:
                return nil
            }
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let identifier = NSUserInterfaceItemIdentifier("lcarsFileRow")
            let rowView = (tableView.makeView(withIdentifier: identifier, owner: self) as? LCARSFileTableRowView)
                ?? LCARSFileTableRowView()
            rowView.identifier = identifier
            rowView.isRowSelected = isRowSelected(row)
            return rowView
        }

        private func shouldReuse(_ cell: NSView, rowKey: String, columnID: String, row: Int) -> Bool {
            configuredCellKeys[ObjectIdentifier(cell)] == cellConfigKey(rowKey: rowKey, columnID: columnID, row: row)
        }

        private func markConfigured(_ cell: NSView, rowKey: String, columnID: String, row: Int) {
            configuredCellKeys[ObjectIdentifier(cell)] = cellConfigKey(rowKey: rowKey, columnID: columnID, row: row)
        }

        private func cellConfigKey(rowKey: String, columnID: String, row: Int) -> String {
            "\(columnID)|\(rowKey)|\(isRowSelected(row) ? "sel" : "norm")"
        }

        private func nameFont(bold: Bool, selected: Bool = false) -> NSFont {
            let size: CGFloat = parent.rowHeight > 20 ? 11 : 10
            let weight: NSFont.Weight = selected ? .heavy : (bold ? .bold : .semibold)
            return NSFont.systemFont(ofSize: size, weight: weight)
        }

        private func detailFont(selected: Bool = false) -> NSFont {
            NSFont.monospacedSystemFont(ofSize: 9, weight: selected ? .semibold : .regular)
        }

        private func loadRichThumbnailIfNeeded(
            for fileEntry: FileEntry,
            cell: NSTableCellView,
            row: Int,
            pointSize: CGFloat
        ) {
            guard !FileThumbnailLoader.isScrolling,
                  FileThumbnailLoader.supportsRichThumbnail(for: fileEntry) else { return }
            let key = fileEntry.url.standardizedFileURL
            if thumbnailTasks[key] != nil { return }
            thumbnailTasks[key] = Task { @MainActor in
                defer { thumbnailTasks.removeValue(forKey: key) }
                let image = await FileThumbnailLoader.thumbnail(for: fileEntry, pointSize: pointSize)
                guard !Task.isCancelled else { return }
                guard let current = self.entry(at: row),
                      current.url.standardizedFileURL == key else { return }
                cell.imageView?.image = image
            }
        }

        private func refreshVisibleThumbnailsAfterScroll() {
            guard let tableView, parent.showThumbnails, !FileThumbnailLoader.isScrolling else { return }
            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.length > 0 else { return }
            let pointSize = parent.rowHeight - 4
            for row in visible.location ..< NSMaxRange(visible) {
                guard rowPresentations.indices.contains(row) else { continue }
                let entry = rowPresentations[row].entry
                guard FileThumbnailLoader.supportsRichThumbnail(for: entry) else { continue }
                guard let cell = tableView.view(atColumn: max(0, thumbColumnIndex), row: row, makeIfNecessary: false) as? NSTableCellView else {
                    continue
                }
                loadRichThumbnailIfNeeded(for: entry, cell: cell, row: row, pointSize: pointSize)
            }
        }

        private func cancelThumbnailTasks() {
            iconPrewarmTask?.cancel()
            iconPrewarmTask = nil
            for task in thumbnailTasks.values {
                task.cancel()
            }
            thumbnailTasks.removeAll(keepingCapacity: true)
        }

        private func textColor(for entry: FileEntry, selected: Bool = false) -> NSColor {
            if entry.isHidden { return selected ? Self.selectedHiddenTextColor : Self.hiddenTextColor }
            if entry.isApplicationBundle { return selected ? Self.selectedAppTextColor : Self.appTextColor }
            if entry.isDirectory { return selected ? Self.selectedDirectoryTextColor : Self.directoryTextColor }
            return selected ? Self.selectedFileTextColor : Self.fileTextColor
        }

        private func styleNameField(_ field: NSTextField?, rowData: RowPresentation, selected: Bool) {
            guard let field else { return }
            field.font = nameFont(bold: rowData.isDirectoryStyle, selected: selected)
            field.textColor = textColor(for: rowData.entry, selected: selected)
            field.shadow = selected ? Self.selectionGlow(for: field.textColor ?? Self.selectedDirectoryTextColor) : nil
        }

        private func styleDetailField(_ field: NSTextField?, selected: Bool) {
            guard let field else { return }
            field.font = detailFont(selected: selected)
            field.textColor = selected ? Self.selectedDetailTextColor : Self.detailTextColor
            field.shadow = selected ? Self.selectionGlow(for: Self.selectedDetailTextColor, blur: 5) : nil
        }

        private static func selectionGlow(for color: NSColor, blur: CGFloat = 8) -> NSShadow {
            let shadow = NSShadow()
            shadow.shadowColor = color.withAlphaComponent(0.95)
            shadow.shadowOffset = .zero
            shadow.shadowBlurRadius = blur
            return shadow
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard let entry = entry(at: row) else { return nil }
            browser.noteDragSourcePane(parent.pane)
            let urls = browser.dragURLs(for: entry, pane: parent.pane)
            return urls.first as NSURL?
        }

        func tableView(
            _ tableView: NSTableView,
            draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint,
            forRowIndexes rowIndexes: IndexSet
        ) {
            browser.noteDragSourcePane(parent.pane)
            FilePaneDragSupport.writeSourcePane(parent.pane, to: session.draggingPasteboard)
            guard let firstRow = rowIndexes.first,
                  let entry = entry(at: firstRow) else { return }
            let urls = browser.dragURLs(for: entry, pane: parent.pane)
            guard urls.count > 1 else { return }
            session.draggingPasteboard.clearContents()
            FilePaneDragSupport.writeSourcePane(parent.pane, to: session.draggingPasteboard)
            session.draggingPasteboard.writeObjects(urls.map { $0 as NSURL })
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard let destination = dropDestination(for: row) else {
                return []
            }
            guard let urls = urlsFromDraggingInfo(info), !urls.isEmpty else {
                return []
            }
            let copy = NSEvent.modifierFlags.contains(.option)
            guard browser.canDrop(urls: urls, onto: destination, copy: copy) else {
                return []
            }

            if row >= 0, let entry = entry(at: row), entry.isDirectory {
                tableView.setDropRow(row, dropOperation: .on)
            } else {
                tableView.setDropRow(-1, dropOperation: .on)
            }
            return preferredDragOperation(for: info)
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard let destination = dropDestination(for: row),
                  let urls = urlsFromDraggingInfo(info),
                  !urls.isEmpty else {
                return false
            }
            let sourcePane = FilePaneDragSupport.sourcePane(from: info)
            return browser.handleAppKitDrop(
                urls: urls,
                onto: destination,
                destinationPane: parent.pane,
                sourcePane: sourcePane
            )
        }

        private func dropDestination(for row: Int) -> URL? {
            if row >= 0, let entry = entry(at: row), entry.isDirectory {
                return entry.url
            }
            return browser.paneCurrentURL(parent.pane)
        }

        private func urlsFromDraggingInfo(_ info: NSDraggingInfo) -> [URL]? {
            let pasteboard = info.draggingPasteboard
            if let urls = pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL], !urls.isEmpty {
                return urls.map(\.standardizedFileURL)
            }
            if let items = pasteboard.pasteboardItems {
                var urls: [URL] = []
                for item in items {
                    if let string = item.string(forType: .fileURL) {
                        let url = URL(string: string) ?? URL(fileURLWithPath: string)
                        urls.append(url.standardizedFileURL)
                    }
                }
                if !urls.isEmpty { return urls }
            }
            return nil
        }

        private func preferredDragOperation(for info: NSDraggingInfo) -> NSDragOperation {
            if NSEvent.modifierFlags.contains(.option) {
                return .copy
            }
            return info.draggingSourceOperationMask.contains(.move) ? .move : .copy
        }

    }
}

final class LCARSFileScrollView: NSScrollView {
    weak var coordinator: NativeFileTableView.Coordinator?
    private var scrollEndTask: Task<Void, Never>?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        coordinator?.validateDropFromScrollView(sender, row: -1) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        coordinator?.validateDropFromScrollView(sender, row: -1) ?? []
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        coordinator?.validateDropFromScrollView(sender, row: -1) != []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        coordinator?.acceptDropFromScrollView(sender, row: -1) ?? false
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        // Keep scroll anchors fresh so live-resize remount can restore position.
        if let table = documentView as? LCARSFileTableView, let pane = table.sourcePaneID {
            FileListScrollMemory.capture(pane: pane, tableView: table, scrollView: self)
        }
        FileThumbnailLoader.setScrolling(self, isScrolling: true)
        scrollEndTask?.cancel()
        scrollEndTask = Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            FileThumbnailLoader.setScrolling(self, isScrolling: false)
            coordinator?.handleScrollActivity()
        }
    }
}

final class LCARSFileTableView: NSTableView {
    weak var coordinator: NativeFileTableView.Coordinator?
    var sourcePaneID: FilePaneID?

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = row(at: point)
        if row >= 0, let entry = coordinator?.entry(at: row) {
            coordinator?.parent.onRightClick(entry, event.locationInWindow)
            return
        }
        coordinator?.parent.onBackgroundRightClick(event.locationInWindow)
    }

    override func mouseDown(with event: NSEvent) {
        if let pane = coordinator?.parent.pane {
            coordinator?.browser.setActivePane(pane)
        }
        let point = convert(event.locationInWindow, from: nil)
        let row = row(at: point)
        guard row >= 0, let entry = coordinator?.entry(at: row) else {
            deselectAll(nil)
            super.mouseDown(with: event)
            return
        }
        if event.clickCount >= 2 {
            if event.modifierFlags.contains(.command), entry.isDirectory, coordinator?.parent.pane == .primary {
                coordinator?.parent.onOpenInNewTab(entry)
            } else {
                coordinator?.parent.onActivate(entry)
            }
            return
        }
        coordinator?.parent.onSelect(entry, event.modifierFlags)
        coordinator?.syncSelectionFromBrowser()
        super.mouseDown(with: event)
    }
}

final class LCARSFileTableRowView: NSTableRowView {
    var isRowSelected = false

    override func drawSelection(in dirtyRect: NSRect) {
        // Selection is shown via brighter LCARS text glow on row cells, not a Finder-style row fill.
    }

    override var isEmphasized: Bool {
        get { false }
        set { }
    }
}