import SwiftUI
import LCARSControls

struct FileSectorPaneView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsPalette) private var palette
    let pane: FilePaneID
    var showOptionsBar: Bool = true

    private var isActive: Bool { navigation.activePane == pane }

    private var paneListWidth: CGFloat {
        metrics.paneListWidth(dualPane: navigation.dualPaneEnabled)
    }

    private var paneShowSizeColumn: Bool {
        navigation.dualPaneEnabled
            ? metrics.showSizeColumn(forPaneWidth: paneListWidth)
            : metrics.showSizeColumn
    }

    private var paneShowModifiedColumn: Bool {
        navigation.dualPaneEnabled
            ? metrics.showModifiedColumn(forPaneWidth: paneListWidth)
            : metrics.showModifiedColumn
    }

    var body: some View {
        VStack(spacing: metrics.scaled(4)) {
            if pane == .primary {
                LCARSSectorTabBar()
            }

            EquatableSectorHeader(
                paneLabel: pane.label,
                pathDisplay: navigation.pathDisplay(for: pane),
                entryCount: navigation.displayedEntries(for: pane).count,
                isActive: isActive,
                activeColor: palette.primary
            )
            .equatable()

            EquatablePaneFileList(
                pane: pane,
                showOptionsBar: showOptionsBar,
                entries: navigation.displayedEntries(for: pane),
                selectedURLs: navigation.paneSelectedURLs(pane),
                filterText: navigation.paneFilterText(pane),
                isActivePane: isActive,
                isDirectoryLoading: navigation.isPaneDirectoryLoading(pane),
                emptyState: navigation.listEmptyState(for: pane),
                showThumbnails: navigation.showThumbnails,
                showHiddenFiles: navigation.showHiddenFiles,
                sortKey: navigation.sortKey,
                sortOrder: navigation.sortOrder,
                listDensity: interfaceSettings.listDensity,
                dualPaneEnabled: navigation.dualPaneEnabled,
                rowHeight: metrics.rowHeight,
                showSizeColumn: paneShowSizeColumn,
                showModifiedColumn: paneShowModifiedColumn
            )
            .equatable()
        }
        .padding(.horizontal, metrics.scaled(4))
        .background(
            RoundedRectangle(cornerRadius: metrics.scaled(4))
                .stroke(isActive ? palette.activeBorder : LCARS.dim.opacity(0.35), lineWidth: isActive ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { browser.setActivePane(pane) }
    }
}

/// Skips redraws when unrelated browser state changes in the opposite pane.
private struct EquatableSectorHeader: View, Equatable {
    let paneLabel: String
    let pathDisplay: String
    let entryCount: Int
    let isActive: Bool
    let activeColor: Color

    static func == (lhs: EquatableSectorHeader, rhs: EquatableSectorHeader) -> Bool {
        lhs.paneLabel == rhs.paneLabel
            && lhs.pathDisplay == rhs.pathDisplay
            && lhs.entryCount == rhs.entryCount
            && lhs.isActive == rhs.isActive
            && lhs.activeColor == rhs.activeColor
    }

    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Text(paneLabel)
                .font(metrics.font(9, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(isActive ? activeColor : LCARS.dim)
                .frame(width: metrics.scaled(72), alignment: .leading)

            Text(pathDisplay)
                .font(metrics.font(8, weight: .semibold))
                .foregroundStyle(LCARSColors.peach)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("\(entryCount)")
                .font(metrics.font(8, weight: .bold))
                .foregroundStyle(LCARS.dim)
        }
        .padding(.horizontal, metrics.scaled(6))
        .padding(.vertical, metrics.scaled(3))
        .background(LCARS.panel.opacity(0.65))
        .clipShape(Capsule())
    }
}

struct LCARSTransferStatusBar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var transfers: TransferAndUndoCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    private var statusText: String {
        if transfers.transferStatusLine.isEmpty {
            return "READY — DRAG BETWEEN PRIMARY AND SECONDARY"
        }
        return transfers.transferStatusLine
    }

    private var progressFraction: Double {
        transfers.transferProgress?.fractionComplete ?? 0
    }

    var body: some View {
        HStack(spacing: metrics.scaled(8)) {
            if transfers.isTransferInProgress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.25))
                        Capsule()
                            .fill(LCARSColors.amber)
                            .frame(width: max(4, geo.size.width * progressFraction))
                    }
                }
                .frame(width: metrics.scaled(72), height: metrics.scaled(8))
            }

            Text(statusText)
                .font(metrics.font(8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            if transfers.canCancelTransfer {
                Button("CANCEL") {
                    browser.cancelActiveTransfer()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                .help("Cancel remaining transfer items")
            }
        }
        .padding(.horizontal, metrics.scaled(12))
        .padding(.vertical, metrics.scaled(4))
        .background(transfers.isTransferInProgress ? LCARSColors.peach : LCARSColors.cyan, in: Capsule())
        .padding(.horizontal, metrics.scaled(8))
        .padding(.bottom, metrics.scaled(2))
    }
}

struct LCARSSectorDivider: View {
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Rectangle()
            .fill(LCARSColors.orange.opacity(0.55))
            .frame(width: max(metrics.scaled(2), 2))
            .padding(.vertical, metrics.scaled(6))
    }
}