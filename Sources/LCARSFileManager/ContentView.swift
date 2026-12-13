import AppKit
import SwiftUI
import LCARSControls

/// Holds the latest geometry without forcing a SwiftUI body pass on every drag pixel.
@MainActor
private final class WindowLayoutTracker {
    var latestSize = CGSize(width: 1280, height: 820)
}

struct ContentView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    /// Observe media session so pin/detach/queue changes refresh without browser publishes.
    @EnvironmentObject private var media: MediaSessionStore
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var preview: PreviewContentCoordinator
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @EnvironmentObject private var detachedWindows: DetachedWindowCoordinator
    @EnvironmentObject private var transfers: TransferAndUndoCoordinator
    @EnvironmentObject private var dialogs: DialogAndContextController
    @Environment(\.openWindow) private var openWindow
    @State private var layoutSize = CGSize(width: 1280, height: 820)
    @State private var metrics = LCARSMetrics(size: CGSize(width: 1280, height: 820))
    @State private var layoutTracker = WindowLayoutTracker()
    /// While true, the heavy LCARS tree is replaced by a stretched bitmap proxy.
    @State private var isLiveResizing = false
    @State private var liveResizeSnapshot: CGImage?

    var body: some View {
        Group {
            if isLiveResizing {
                // Unmount the full tree for the drag duration (tables, fonts, representables).
                if let liveResizeSnapshot {
                    liveResizeProxy(liveResizeSnapshot)
                } else {
                    LCARS.black.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                mainChrome
            }
        }
        .environment(\.lcarsMetrics, metrics)
        .environment(\.lcarsPalette, LCARSPalette.forAlert(interfaceSettings.alertMode))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        layoutTracker.latestSize = geometry.size
                        applyLayout(geometry.size, force: true)
                    }
                    .onChange(of: geometry.size) { newSize in
                        layoutTracker.latestSize = newSize
                        guard !isLiveResizing, !LiveResizeGate.isActive else { return }
                        applyLayout(newSize, force: false)
                    }
            }
        }
        .background {
            LiveResizeMonitor { event in
                handleLiveResize(event)
            }
        }
        .onChange(of: interfaceSettings.listDensity) { _ in
            applyLayout(layoutTracker.latestSize, force: true)
        }
        .onChange(of: media.mediaPlayerDetachToken) { _ in
            if media.mediaPlayerDetached {
                openWindow(id: LCARSMediaPlayerWindowID.value)
            }
        }
        .onChange(of: detachedWindows.engineeringDisplayDetachToken) { _ in
            if detachedWindows.engineeringDisplayDetached {
                openWindow(id: LCARSEngineeringWindowID.value)
            }
        }
        .onChange(of: detachedWindows.enterpriseSchematicDetachToken) { _ in
            if detachedWindows.enterpriseSchematicDetached {
                openWindow(id: LCARSSchematicWindowID.value)
            }
        }
        .onChange(of: media.mediaPlayerDetached) { detached in
            if !detached {
                MediaPlayerWindowController.closeDetachedPlayer()
            }
        }
        .onChange(of: detachedWindows.engineeringDisplayDetached) { detached in
            if !detached {
                EngineeringWindowController.closeDetachedEngineering()
            }
        }
        .onChange(of: detachedWindows.enterpriseSchematicDetached) { detached in
            if !detached {
                SchematicWindowController.closeDetachedSchematic()
            }
        }
        .onChange(of: media.previewAudioURL) { _ in
            if !media.isMediaPlaybackActive {
                MediaPlayerWindowController.closeDetachedPlayer()
            }
        }
        .onChange(of: media.previewVideoURL) { _ in
            if !media.isMediaPlaybackActive {
                MediaPlayerWindowController.closeDetachedPlayer()
            }
        }
        .frame(minWidth: navigation.dualPaneEnabled ? 960 : 720, minHeight: 380)
        .background {
            if !isLiveResizing, media.isPinnedMediaActive, media.isMediaQueueActive {
                MediaQueueInputHandler()
            }
        }
        .onAppear {
            ContextMenuClickDispatcher.bind(browser: browser)
        }
    }

    // MARK: - Live resize

    @ViewBuilder
    private func liveResizeProxy(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1.0)
            .resizable()
            .interpolation(.low)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LCARS.black)
            .allowsHitTesting(false)
    }

    private func handleLiveResize(_ event: LiveResizeEvent) {
        switch event {
        case .started(let snapshot):
            liveResizeSnapshot = snapshot
            isLiveResizing = true
        case .ended:
            applyLayout(layoutTracker.latestSize, force: true)
            isLiveResizing = false
            liveResizeSnapshot = nil
        }
    }

    // MARK: - Main chrome (unmounted during live resize)

    @ViewBuilder
    private var mainChrome: some View {
        ZStack {
            ZStack(alignment: .bottomLeading) {
                VStack(spacing: 0) {
                    LCARSHeaderBar()
                        .frame(height: metrics.headerHeight)

                    HStack(alignment: .top, spacing: 0) {
                        LCARSSidebar()
                            .frame(width: metrics.sidebarWidth)

                        VStack(spacing: 0) {
                            if navigation.dualPaneEnabled || transfers.isTransferInProgress {
                                LCARSTransferStatusBar()
                            }

                            HStack(alignment: .top, spacing: 0) {
                                if navigation.dualPaneEnabled {
                                    FileSectorPaneView(pane: .primary, showOptionsBar: true)
                                        .frame(maxWidth: .infinity)

                                    LCARSSectorDivider()

                                    FileSectorPaneView(pane: .secondary, showOptionsBar: false)
                                        .frame(maxWidth: .infinity)
                                } else if preview.showingPreview {
                                    EquatableSectorStackPane()
                                        .frame(width: metrics.fileListWidthWhenPreview)
                                } else {
                                    EquatableSectorStackPane()
                                        .frame(maxWidth: .infinity)
                                }

                                if preview.showingPreview {
                                    PreviewView()
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if browser.showingTerminal {
                                LCARSTerminalPanel()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxHeight: .infinity)

                    LCARSFooter()
                }
                .background(LCARS.black)
                .overlay {
                    Rectangle()
                        .fill(interfaceSettings.alertMode.chromeTint)
                        .allowsHitTesting(false)
                }
                .textCase(.uppercase)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .directoryFileDrop(
                    pane: navigation.dualPaneEnabled ? navigation.activePane : .primary,
                    enabled: !navigation.dualPaneEnabled
                )
                .background {
                    DirectoryInputHandler()
                }

                if let menu = dialogs.activeContextMenu {
                    LCARSContextMenuOverlay(menu: menu, containerSize: layoutSize)
                        .zIndex(1000)
                        .allowsHitTesting(true)
                }

                if media.needsDockedMediaPlaybackHost,
                   media.audioPlayer.webKitController != nil {
                    PinnedMediaPlaybackHost()
                        .zIndex(-1)
                }

                if media.isPinnedMediaActive {
                    MiniMediaPlayer()
                        .padding(.trailing, metrics.scaled(10))
                        .padding(.bottom, metrics.footerHeight + metrics.scaled(6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .zIndex(50)
                }
            }

            if let dialog = dialogs.activeDialog {
                Color.black.opacity(0.75)
                    .ignoresSafeArea()
                    .onTapGesture {
                        if dialog != .enterpriseSchematic
                            && dialog != .engineeringDisplay {
                            browser.cancelDialog()
                        }
                    }

                dialogContent(for: dialog, containerSize: layoutSize)
            }
        }
    }

    private func applyLayout(_ size: CGSize, force: Bool) {
        let sizeChanged =
            abs(size.width - layoutSize.width) > 0.5
            || abs(size.height - layoutSize.height) > 0.5

        if force || abs(size.width - layoutSize.width) > 24
            || abs(size.height - layoutSize.height) > 24 {
            if sizeChanged {
                layoutSize = size
            }
        }

        let proposed = LCARSMetrics(size: size, density: interfaceSettings.listDensity)
        if force {
            if metrics != proposed {
                metrics = proposed
            }
        } else if LCARSMetrics.shouldUpdate(from: metrics, to: proposed) {
            metrics = proposed
        }
    }

    @ViewBuilder
    private func dialogContent(for dialog: BrowserDialog, containerSize: CGSize) -> some View {
        switch dialog {
        case .enterpriseSchematic:
            if !detachedWindows.enterpriseSchematicDetached {
                LCARSEnterpriseSchematicDialog(
                    containerSize: containerSize,
                    onClose: { browser.closeEnterpriseSchematic() }
                )
            }
        case .engineeringDisplay:
            if !detachedWindows.engineeringDisplayDetached {
                LCARSEngineeringDisplayDialog(
                    containerSize: containerSize,
                    onClose: { browser.closeEngineeringDisplay() }
                )
            }
        case .newFolder:
            LCARSInputDialog(
                title: "NEW FOLDER",
                label: "ENTER DIRECTORY DESIGNATION",
                text: $dialogs.dialogText,
                confirmTitle: "CONFIRM",
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .rename:
            LCARSInputDialog(
                title: "RENAME",
                label: "ENTER NEW DESIGNATION",
                text: $dialogs.dialogText,
                confirmTitle: "CONFIRM",
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .delete:
            LCARSConfirmDialog(
                title: browser.isViewingTrash ? "DELETE PERMANENTLY" : "MOVE TO TRASH",
                message: browser.deleteConfirmationMessage,
                confirmTitle: browser.isViewingTrash ? "YES — DELETE" : "YES — TRASH",
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .emptyTrash:
            LCARSConfirmDialog(
                title: "EMPTY TRASH",
                message: browser.emptyTrashConfirmationMessage,
                confirmTitle: "YES — EMPTY",
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .addPin:
            LCARSInputDialog(
                title: "PIN DIRECTORY",
                label: "ENTER PIN DESIGNATION",
                text: $dialogs.dialogText,
                confirmTitle: "PIN",
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .fileInfo:
            LCARSFileInfoDialog(
                report: dialogs.fileInfoReport ?? FileInfoReport.loading(title: "…"),
                onClose: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(420, containerSize.width * 0.92))
        case .help:
            LCARSHelpDialog(
                containerSize: containerSize,
                onClose: { browser.cancelDialog() },
                onRevealHelpFile: { browser.revealHelpFile() }
            )
        case .moveTo:
            LCARSMoveToDialog(containerSize: containerSize)
        case .conflictResolve:
            LCARSConflictDialog(
                title: "FILE CONFLICT",
                message: transfers.pendingConflict?.message ?? "",
                onKeepBoth: { browser.resolveConflict(.keepBoth) },
                onReplace: { browser.resolveConflict(.replace) },
                onSkip: { browser.resolveConflict(.skip) },
                onCancel: { browser.cancelConflict() }
            )
            .frame(maxWidth: min(460, containerSize.width * 0.92))
        case .replacementStashRecovery:
            LCARSConfirmDialog(
                title: "REPLACEMENT RECOVERY",
                message: browser.replacementStashRecoveryMessage,
                confirmTitle: "RESTORE",
                confirmColor: LCARSColors.cyan,
                secondaryTitle: "DISCARD",
                secondaryColor: LCARSColors.salmon,
                cancelTitle: "LATER",
                onConfirm: { browser.restorePendingReplacementStashes() },
                onSecondary: { browser.discardPendingReplacementStashes() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(520, containerSize.width * 0.92))
        case .batchRename:
            LCARSBatchRenameDialog(
                onConfirm: { browser.confirmDialog() },
                onCancel: { browser.cancelDialog() }
            )
            .frame(maxWidth: min(480, containerSize.width * 0.92))
        case .editLocations:
            LCARSLocationsEditorDialog(
                onSave: { browser.saveLocationsEditor() },
                onCancel: { browser.cancelLocationsEditor() }
            )
            .frame(maxWidth: min(520, containerSize.width * 0.92))
        }
    }
}
