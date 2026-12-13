import Foundation

/// Assembles context-menu specs from a capability snapshot — no AppKit / SwiftUI.
public enum ContextMenuAssembler {
    private static let openWithTints: [ContextMenuTint] = [
        .orange, .amber, .peach, .salmon, .magenta, .purple, .lavender, .blue, .cyan,
    ]

    public static func fileMenu(entry: FileEntry, capabilities: FileContextMenuCapabilities) -> ContextMenuBuild {
        var items: [ContextMenuSpec] = []
        let selectionCount = capabilities.selectionCount

        if capabilities.isViewingTrash, selectionCount == 1 {
            let label = capabilities.putBackDestinationLabel.map { "PUT BACK → \($0)" } ?? "PUT BACK"
            items.append(.init(label: label, tint: .salmon, action: .putBack, enabled: capabilities.canPutBack))
        }

        if selectionCount == 1 {
            if entry.isApplicationBundle {
                items.append(.init(label: "LAUNCH", tint: .blue, action: .open))
                items.append(.init(label: "SHOW PACKAGE CONTENTS", tint: .lavender, action: .showPackageContents))
                items.append(.init(label: "INFO", tint: .peach, action: .fileInfo))
            } else if entry.isDirectory {
                items.append(.init(label: "OPEN", tint: .blue, action: .open))
                if capabilities.paneIsPrimary, capabilities.canAddSectorTab {
                    items.append(.init(label: "OPEN IN NEW TAB", tint: .cyan, action: .openInNewTab))
                }
                if capabilities.hasClipboardItems {
                    items.append(.init(
                        label: "PASTE INTO",
                        tint: .lavender,
                        action: .pasteIntoDirectory(entry.url),
                        enabled: capabilities.canPasteIntoEntry
                    ))
                }
                if !capabilities.isPinned {
                    items.append(.init(label: "PIN", tint: .magenta, action: .pin))
                }
                if capabilities.isMountRoot {
                    items.append(.init(label: "EJECT", tint: .red, action: .ejectVolume))
                }
                if !capabilities.isViewingTrash {
                    items.append(starItem(isStarred: capabilities.isStarred))
                }
                items.append(.init(label: "INFO", tint: .peach, action: .fileInfo))
            } else {
                if capabilities.isDiskImage, !capabilities.isViewingTrash {
                    items.append(.init(label: "MOUNT", tint: .blue, action: .open))
                } else {
                    items.append(.init(label: "OPEN", tint: .blue, action: .open))
                }
                if !capabilities.isDiskImage {
                    items.append(contentsOf: openWithItems(capabilities.openWithApps))
                }
                if capabilities.isMediaFile {
                    items.append(.init(label: "PLAY", tint: .lavender, action: .preview))
                } else if capabilities.canPreview {
                    items.append(.init(label: "PREVIEW", tint: .lavender, action: .preview))
                }
                if capabilities.prefersQuickLook {
                    items.append(.init(label: "QUICK LOOK", tint: .salmon, action: .quickLook))
                }
                if capabilities.canExtract {
                    items.append(.init(label: "EXTRACT", tint: .cyan, action: .extractArchive))
                }
                if !capabilities.isViewingTrash {
                    items.append(starItem(isStarred: capabilities.isStarred))
                }
                items.append(.init(label: "INFO", tint: .peach, action: .fileInfo))
            }
        }

        if !capabilities.isViewingTrash, capabilities.selectionCount > 0 {
            if capabilities.canCompressZip {
                items.append(.init(label: "COMPRESS TO ZIP", tint: .amber, action: .compressToZip))
            }
            if capabilities.canCompress7z {
                items.append(.init(label: "COMPRESS TO 7Z", tint: .blue, action: .compressTo7z))
            }
        }

        items.append(contentsOf: [
            .init(label: "COPY", tint: .lavender, action: .copy),
            .init(label: "CUT", tint: .purple, action: .cut),
            .init(label: "DUPLICATE", tint: .blue, action: .duplicate, enabled: capabilities.hasSelection),
            .init(label: "MOVE TO...", tint: .cyan, action: .moveTo, enabled: capabilities.hasSelection),
            .init(label: "REVEAL", tint: .cyan, action: .reveal, enabled: capabilities.hasSelection),
            .init(label: "RENAME", tint: .purple, action: .rename, enabled: capabilities.canRename),
            .init(label: "DELETE", tint: .red, action: .delete, enabled: capabilities.hasSelection),
        ])

        let header = selectionCount > 1 ? "\(selectionCount) SELECTED" : entry.name
        return ContextMenuBuild(header: header, items: items)
    }

    public static func directoryMenu(capabilities: DirectoryContextMenuCapabilities) -> ContextMenuBuild {
        var items: [ContextMenuSpec] = []
        if capabilities.isViewingTrash {
            items.append(.init(
                label: "EMPTY TRASH",
                tint: .red,
                action: .emptyTrash,
                enabled: capabilities.canEmptyTrash
            ))
        }
        if capabilities.canEjectVolume {
            items.append(.init(label: "EJECT VOLUME", tint: .red, action: .ejectVolume))
        }
        items.append(.init(
            label: capabilities.dualPaneEnabled ? "✓ DUAL PANE" : "DUAL PANE",
            tint: .blue,
            action: .toggleDualPane
        ))
        if capabilities.paneIsPrimary {
            items.append(.init(
                label: "NEW SECTOR TAB",
                tint: .cyan,
                action: .newSectorTab,
                enabled: capabilities.canAddSectorTab
            ))
        }
        items.append(.init(label: "— ALERT", tint: .lavender, action: .refresh, enabled: false, isSectionHeader: true))
        if capabilities.isAlertPostureActive {
            items.append(.init(label: "STAND DOWN", tint: .cyan, action: .dismissAlertPosture))
        } else {
            items.append(.init(label: "YELLOW ALERT", tint: .amber, action: .setYellowAlert))
            items.append(.init(label: "RED ALERT", tint: .red, action: .setRedAlert))
        }
        items.append(contentsOf: [
            .init(label: "— SORT", tint: .lavender, action: .refresh, enabled: false, isSectionHeader: true),
            .init(label: capabilities.sortNameLabel, tint: .orange, action: .sortByName),
            .init(label: capabilities.sortSizeLabel, tint: .amber, action: .sortBySize),
            .init(label: capabilities.sortDateLabel, tint: .peach, action: .sortByDate),
            .init(label: "— VIEW", tint: .lavender, action: .refresh, enabled: false, isSectionHeader: true),
            .init(
                label: capabilities.listDensityIsList ? "✓ LIST DENSITY" : "LIST DENSITY",
                tint: .blue,
                action: .densityList
            ),
            .init(
                label: capabilities.listDensityIsList ? "COMPACT DENSITY" : "✓ COMPACT DENSITY",
                tint: .cyan,
                action: .densityCompact
            ),
            .init(
                label: capabilities.showHiddenFiles ? "✓ SHOW HIDDEN" : "SHOW HIDDEN",
                tint: .lavender,
                action: .toggleHiddenFiles
            ),
            .init(
                label: capabilities.showThumbnails ? "✓ THUMBNAILS" : "THUMBNAILS",
                tint: .salmon,
                action: .toggleThumbnails
            ),
            .init(label: "—", tint: .lavender, action: .refresh, enabled: false, isSectionHeader: true),
            .init(label: "NEW FOLDER", tint: .salmon, action: .newFolder, enabled: !capabilities.isViewingTrash),
            .init(label: "PASTE", tint: .lavender, action: .paste, enabled: capabilities.canPaste),
            .init(
                label: "MOVE TO...",
                tint: .cyan,
                action: .moveTo,
                enabled: capabilities.hasSelection && !capabilities.isViewingTrash
            ),
            .init(label: "RESCAN", tint: .amber, action: .refresh),
            .init(label: "INFO", tint: .peach, action: .directoryInfo),
            .init(label: "PIN HERE", tint: .magenta, action: .pin, enabled: !capabilities.isViewingTrash),
            .init(label: "PARENT", tint: .orange, action: .parent, enabled: capabilities.canGoUp),
        ])
        return ContextMenuBuild(header: capabilities.directoryHeader, items: items)
    }

    public static func pinMenu(id: UUID, label: String) -> ContextMenuBuild {
        ContextMenuBuild(header: label, items: [
            .init(label: "OPEN", tint: .blue, action: .openPinned(id)),
            .init(label: "REMOVE PIN", tint: .red, action: .removePin(id)),
        ])
    }

    public static func recentMenu(id: UUID, label: String) -> ContextMenuBuild {
        ContextMenuBuild(header: label, items: [
            .init(label: "OPEN", tint: .blue, action: .openRecent(id)),
            .init(label: "REMOVE", tint: .red, action: .removeRecent(id)),
        ])
    }

    public static func starredMenu(id: UUID, label: String) -> ContextMenuBuild {
        ContextMenuBuild(header: label, items: [
            .init(label: "OPEN", tint: .blue, action: .openStarred(id)),
            .init(label: "REMOVE", tint: .red, action: .removeStarred(id)),
        ])
    }

    public static func locationMenu(id: UUID, label: String) -> ContextMenuBuild {
        ContextMenuBuild(header: label, items: [
            .init(label: "OPEN", tint: .blue, action: .openLocation(id)),
            .init(label: "EDIT", tint: .cyan, action: .editLocation(id)),
            .init(label: "REMOVE", tint: .red, action: .removeLocation(id)),
        ])
    }

    public static func sectorTabMenu(id: UUID, title: String, canAdd: Bool, canClose: Bool) -> ContextMenuBuild {
        ContextMenuBuild(header: title, items: [
            .init(label: "SELECT", tint: .blue, action: .selectSectorTab(id)),
            .init(label: "NEW SECTOR TAB", tint: .cyan, action: .newSectorTab, enabled: canAdd),
            .init(label: "CLOSE TAB", tint: .red, action: .closeSectorTab(id), enabled: canClose),
        ])
    }

    private static func starItem(isStarred: Bool) -> ContextMenuSpec {
        if isStarred {
            return .init(label: "UNSTAR", tint: .amber, action: .unstar)
        }
        return .init(label: "STAR", tint: .amber, action: .star)
    }

    private static func openWithItems(_ apps: [OpenWithAppCapability]) -> [ContextMenuSpec] {
        var items: [ContextMenuSpec] = [
            .init(label: "OPEN WITH", tint: .cyan, action: .open, isSectionHeader: true),
        ]
        for (index, app) in apps.enumerated() {
            items.append(.init(
                label: app.name,
                tint: openWithTints[index % openWithTints.count],
                action: .openWithApp(app.path)
            ))
        }
        items.append(.init(label: "OTHER APP...", tint: .cyan, action: .openWithOther))
        return items
    }
}
