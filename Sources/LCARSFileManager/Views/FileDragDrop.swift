import AppKit
import SwiftUI
import LCARSControls
import UniformTypeIdentifiers

struct FileEntryDragModifier: ViewModifier {
    @EnvironmentObject private var browser: FileBrowserModel
    let entry: FileEntry
    let pane: FilePaneID

    func body(content: Content) -> some View {
        content.onDrag { browser.dragItemProvider(for: entry, pane: pane) }
    }
}

struct FileEntryDropModifier: ViewModifier {
    @EnvironmentObject private var browser: FileBrowserModel
    let destinationDirectory: URL
    let destinationPane: FilePaneID
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(LCARSColors.cyan, lineWidth: 2)
                }
            }
            .onDrop(
                of: [UTType.fileURL],
                isTargeted: $isTargeted,
                perform: { providers in
                    let sourcePane = FilePaneDragSupport.readSourcePane(from: NSPasteboard(name: .drag))
                    browser.handleDrop(
                        providers: providers,
                        onto: destinationDirectory,
                        destinationPane: destinationPane,
                        sourcePane: sourcePane
                    )
                    return true
                }
            )
    }
}

struct DirectoryDropModifier: ViewModifier {
    @EnvironmentObject private var browser: FileBrowserModel
    let pane: FilePaneID
    var enabled = true
    @State private var isTargeted = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: metricsCornerRadius)
                            .stroke(LCARSColors.orange.opacity(0.8), lineWidth: 2)
                            .padding(2)
                    }
                }
                .onDrop(
                    of: [UTType.fileURL],
                    isTargeted: $isTargeted,
                    perform: { providers in
                        let sourcePane = FilePaneDragSupport.readSourcePane(from: NSPasteboard(name: .drag))
                        browser.handleDrop(
                            providers: providers,
                            onto: browser.paneCurrentURL(pane),
                            destinationPane: pane,
                            sourcePane: sourcePane
                        )
                        return true
                    }
                )
        } else {
            content
        }
    }

    private var metricsCornerRadius: CGFloat { 10 }
}

extension View {
    func fileEntryDrag(_ entry: FileEntry, pane: FilePaneID = .primary) -> some View {
        modifier(FileEntryDragModifier(entry: entry, pane: pane))
    }

    func fileEntryDrop(into directory: URL, pane: FilePaneID = .primary) -> some View {
        modifier(FileEntryDropModifier(destinationDirectory: directory, destinationPane: pane))
    }

    func directoryFileDrop(pane: FilePaneID = .primary, enabled: Bool = true) -> some View {
        modifier(DirectoryDropModifier(pane: pane, enabled: enabled))
    }
}