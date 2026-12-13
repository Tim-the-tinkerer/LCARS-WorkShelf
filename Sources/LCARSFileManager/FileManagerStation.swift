import AppKit
import SwiftUI
import LCARSStationSupport

/// Owns the browser and its detached displays for the lifetime of the suite.
@MainActor
public final class FileManagerStationSession: NSObject, ObservableObject {
    private var openedBrowser: FileBrowserModel?

    public override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(shutdown(_:)),
            name: NSApplication.willTerminateNotification, object: nil
        )
    }

    fileprivate var browser: FileBrowserModel {
        if let openedBrowser { return openedBrowser }
        let model = FileBrowserModel()
        openedBrowser = model
        return model
    }

    public static func recentFolders() -> [RecentFolder] {
        RecentFolderStore.load()
    }

    public func openLocation(_ url: URL) {
        browser.goTo(url)
    }

    @objc private func shutdown(_ notification: Notification) {
        openedBrowser?.shutdown()
    }
}

@MainActor
public struct FileManagerStation: Scene {
    private let session: FileManagerStationSession

    public init(session: FileManagerStationSession) {
        self.session = session
    }

    public var body: some Scene {
        Window(StationID.fileManager.title, id: StationID.fileManager.rawValue) {
            let browser = session.browser
            ContentView()
                .lcarsBrowserEnvironment(browser)
                .focusedSceneValue(\.lcarsFileBrowser, browser)
        }
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)

        Window("LCARS Media Player", id: LCARSMediaPlayerWindowID.value) {
            DetachedMediaPlayerView()
                .lcarsBrowserEnvironment(session.browser)
        }
        .defaultSize(width: 480, height: 560)
        .commandsRemoved()

        Window("LCARS Engineering Display", id: LCARSEngineeringWindowID.value) {
            DetachedEngineeringDisplayView()
                .lcarsBrowserEnvironment(session.browser)
        }
        .defaultSize(width: 1280, height: 820)
        .commandsRemoved()

        Window("LCARS Vessel Schematic", id: LCARSSchematicWindowID.value) {
            DetachedEnterpriseSchematicView()
                .lcarsBrowserEnvironment(session.browser)
        }
        .defaultSize(width: 1280, height: 820)
        .commandsRemoved()
    }
}

private struct FileBrowserFocusKey: FocusedValueKey {
    typealias Value = FileBrowserModel
}

private extension FocusedValues {
    var lcarsFileBrowser: FileBrowserModel? {
        get { self[FileBrowserFocusKey.self] }
        set { self[FileBrowserFocusKey.self] = newValue }
    }
}

public struct FileManagerStationCommands: Commands {
    @FocusedValue(\.lcarsFileBrowser) private var browser

    public init() {}

    public var body: some Commands {
        if let browser {
            LCARSCommands(browser: browser)
        }
    }
}

struct LCARSCommands: Commands {
    @ObservedObject var browser: FileBrowserModel
    @ObservedObject var navigation: NavigationAndSectorTabCoordinator
    @ObservedObject var interfaceSettings: AlertAndInterfaceSettingsController
    @ObservedObject var detachedWindows: DetachedWindowCoordinator
    @ObservedObject var transfers: TransferAndUndoCoordinator
    @ObservedObject var media: MediaSessionStore
    @ObservedObject var dialogs: DialogAndContextController

    init(browser: FileBrowserModel) {
        self.browser = browser
        self.navigation = browser.navigation
        self.interfaceSettings = browser.interfaceSettings
        self.detachedWindows = browser.detachedWindows
        self.transfers = browser.transfers
        self.media = browser.media
        self.dialogs = browser.dialogs
    }

    var body: some Commands {
        CommandGroup(replacing: .help) {
                Button("LCARS File Manager Help") {
                    browser.showHelp()
                }
                .keyboardShortcut("?", modifiers: .command)

                Button("Reveal Help File") {
                    browser.revealHelpFile()
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Folder") {
                    browser.requestNewFolder()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandMenu("View") {
                Button("Engineering Display") {
                    browser.showEngineeringDisplay()
                }

                Button("Detach Engineering Display") {
                    browser.detachEngineeringDisplay()
                }
                .disabled(dialogs.activeDialog != .engineeringDisplay || detachedWindows.engineeringDisplayDetached)

                Button("Dock Engineering Display") {
                    browser.attachEngineeringDisplay()
                }
                .disabled(!detachedWindows.engineeringDisplayDetached)

                Button("Vessel Schematic") {
                    browser.showEnterpriseSchematic()
                }

                Button("Detach Vessel Schematic") {
                    browser.detachEnterpriseSchematic()
                }
                .disabled(dialogs.activeDialog != .enterpriseSchematic || detachedWindows.enterpriseSchematicDetached)

                Button("Dock Vessel Schematic") {
                    browser.attachEnterpriseSchematic()
                }
                .disabled(!detachedWindows.enterpriseSchematicDetached)

                Divider()
                Button("Sort by Name") { browser.applySort(key: .name) }
                Button("Sort by Size") { browser.applySort(key: .size) }
                Button("Sort by Date") { browser.applySort(key: .date) }

                Button("Reverse Sort Order") { browser.toggleSortOrder() }

                Divider()

                Button("List Density") { browser.setListDensity(.list) }
                Button("Compact Density") { browser.setListDensity(.compact) }

                Divider()

                Button("Show Hidden Files") { browser.toggleShowHiddenFiles() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])

                Toggle("Thumbnail Previews", isOn: Binding(
                    get: { navigation.showThumbnails },
                    set: { browser.setShowThumbnails($0) }
                ))

                Toggle("Dual Pane", isOn: Binding(
                    get: { navigation.dualPaneEnabled },
                    set: { browser.setDualPaneEnabled($0) }
                ))

                Divider()

                Button("New Sector Tab") {
                    browser.newSectorTab()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(!navigation.canAddSectorTab)

                Button("Close Sector Tab") {
                    browser.closeActiveSectorTab()
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(navigation.sectorTabs.count <= 1)

                Button("Next Sector Tab") {
                    browser.selectAdjacentSectorTab(offset: 1)
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button("Previous Sector Tab") {
                    browser.selectAdjacentSectorTab(offset: -1)
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])

                Divider()

                Button("Yellow Alert") {
                    browser.setAlertPosture(.yellowAlert)
                }
                .keyboardShortcut("y", modifiers: [.command, .shift])

                Button("Red Alert") {
                    browser.setAlertPosture(.redAlert)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift, .control])

                Button("Stand Down") {
                    browser.dismissAlertPosture()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!interfaceSettings.isAlertPostureActive)

                Divider()

                Toggle("Sound Effects", isOn: Binding(
                    get: { interfaceSettings.soundEnabled },
                    set: { browser.setSoundEnabled($0) }
                ))

                Toggle("Computer Voice", isOn: Binding(
                    get: { interfaceSettings.voiceEnabled },
                    set: { browser.setVoiceEnabled($0) }
                ))

                Divider()

                Button("Detach Media Player") {
                    browser.detachMediaPlayer()
                }
                .disabled(!media.isMediaPlaybackActive || media.mediaPlayerDetached)

                Button("Dock Media Player") {
                    browser.attachMediaPlayer()
                }
                .disabled(!media.mediaPlayerDetached)

                Button("Detached Mini Player") {
                    browser.setDetachedPlayerMiniMode(true)
                }
                .disabled(!media.mediaPlayerDetached || media.detachedPlayerMiniMode)

                Button("Detached Full Player") {
                    browser.setDetachedPlayerMiniMode(false)
                }
                .disabled(!media.mediaPlayerDetached || !media.detachedPlayerMiniMode)
            }
            CommandMenu("LCARS") {
                Button("Go to Path") {
                    browser.beginPathEditing()
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("Parent Directory") {
                    browser.goUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button("Rescan Directory") {
                    browser.rescanDirectory()
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                Button("Open") {
                    browser.openSelected()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(!browser.hasSelection)

                Button("Open Selection") {
                    browser.activateSelected()
                }
                .keyboardShortcut(.return)
                .disabled(!browser.hasSelection)

                Button("Select Previous") {
                    browser.selectAdjacentEntry(offset: -1)
                }
                .keyboardShortcut(.upArrow)

                Button("Select Next") {
                    browser.selectAdjacentEntry(offset: 1)
                }
                .keyboardShortcut(.downArrow)

                Button("Reveal in Finder") {
                    browser.revealSelected()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!browser.hasSelection)

                Button("Preview") {
                    browser.previewSelected()
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!browser.canPreviewSelection)

                Button("Quick Look") {
                    browser.quickLookSelected()
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!browser.canQuickLookSelection)

                Button("Previous Image") {
                    browser.previewAdjacentImage(offset: -1)
                }
                .keyboardShortcut(.leftArrow)
                .disabled(!browser.canNavigatePreviewImages(offset: -1))

                Button("Next Image") {
                    browser.previewAdjacentImage(offset: 1)
                }
                .keyboardShortcut(.rightArrow)
                .disabled(!browser.canNavigatePreviewImages(offset: 1))

                Button("Pin Directory") {
                    browser.requestAddPinnedDirectory()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Toggle Terminal") {
                    browser.toggleTerminal()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Divider()

                Button(transfers.undoStack.statusLabel.isEmpty ? "Undo" : transfers.undoStack.statusLabel) {
                    browser.performUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!browser.canUndo)

                Divider()

                Button("Copy") {
                    browser.copySelected()
                }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(!browser.hasSelection)

                Button("Cut") {
                    browser.cutSelected()
                }
                .keyboardShortcut("x", modifiers: .command)
                .disabled(!browser.hasSelection)

                Button("Paste") {
                    browser.pasteIntoCurrentDirectory()
                }
                .keyboardShortcut("v", modifiers: .command)
                .disabled(!browser.canPaste)

                Button("Duplicate") {
                    browser.duplicateSelected()
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!browser.hasSelection)

                Button("Move To…") {
                    browser.requestMoveTo()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!browser.hasSelection)

                Divider()

                Button("Open Trash") {
                    browser.goTo(browser.trashURL)
                }

                Button("Empty Trash") {
                    browser.requestEmptyTrash()
                }
                .disabled(!browser.canEmptyTrash)

                Button("Put Back") {
                    browser.putBackSelectedFromTrash()
                }
                .disabled(!browser.canPutBackSelectedFromTrash)

                Button("Eject Volume") {
                    browser.ejectMountedVolume()
                }
                .disabled(!browser.canEjectMountedVolume)

                Divider()

                Button("Rename") {
                    browser.requestRename()
                }
                .disabled(!browser.canRename)

                Button("Delete") {
                    browser.requestDelete()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!browser.hasSelection)

                Button("Select All") {
                    browser.selectAll()
                }
                .keyboardShortcut("a", modifiers: .command)
            }
    }
}
