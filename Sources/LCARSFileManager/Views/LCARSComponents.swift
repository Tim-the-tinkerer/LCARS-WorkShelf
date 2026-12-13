import LCARSChronometry
import SwiftUI
import LCARSControls

struct LCARSHeaderBar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Text("LCARS")
                .font(metrics.font(13, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(.black)
                .frame(width: metrics.sidebarWidth - metrics.scaled(8), alignment: .leading)
                .padding(.leading, metrics.scaled(16))
                .padding(.bottom, metrics.scaled(4))
                .background(
                    interfaceSettings.alertMode.headerBadgeColor,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: metrics.elbowRadius,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 0
                    )
                )

            HStack(spacing: metrics.scaled(10)) {
                if metrics.showStardate {
                    StardatePanel()
                }

                LCARSPathBar()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, metrics.scaled(14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(interfaceSettings.alertMode.pathBarColor, in: Capsule())

            if metrics.showStatusPill {
                Button {
                    if interfaceSettings.isAlertPostureActive {
                        browser.dismissAlertPosture()
                    }
                } label: {
                    HStack(spacing: metrics.scaled(4)) {
                        Text(interfaceSettings.alertMode.statusPillLabel)
                        if interfaceSettings.isAlertPostureActive {
                            Text("×")
                                .font(metrics.font(10, weight: .bold))
                        }
                    }
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .padding(.horizontal, metrics.scaled(12))
                    .frame(maxHeight: .infinity)
                    .background(
                        interfaceSettings.alertMode.statusPillColor,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .help(interfaceSettings.isAlertPostureActive ? "Stand down — dismiss alert posture" : interfaceSettings.alertMode.statusPillLabel)
            }
        }
        .padding(.trailing, metrics.scaled(8))
        .overlay {
            Rectangle()
                .fill(interfaceSettings.alertMode.chromeTint)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Path bar

struct LCARSPathBar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics
    @FocusState private var pathFieldFocused: Bool

    var body: some View {
        Group {
            if navigation.isEditingPath {
                TextField("PATH...", text: Binding(
                    get: { navigation.pathEditText },
                    set: { navigation.pathEditText = $0 }
                ))
                    .textFieldStyle(.plain)
                    .font(metrics.monoFont(11))
                    .foregroundStyle(.black)
                    .textCase(nil)
                    .lineLimit(1)
                    .focused($pathFieldFocused)
                    .onSubmit { browser.commitPathEditing() }
                    .onExitCommand { browser.cancelPathEditing() }
            } else {
                Text(navigation.pathDisplay)
                    .font(metrics.font(11, weight: .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { browser.beginPathEditing() }
                    .help("Click to edit path (⌘L)")
            }
        }
        .onChange(of: navigation.isEditingPath) { editing in
            pathFieldFocused = editing
        }
        .onChange(of: pathFieldFocused) { focused in
            if !focused, navigation.isEditingPath {
                browser.commitPathEditing()
            }
        }
    }
}

// MARK: - Stardate panel

struct StardatePanel: View {
    /// 1 Hz clock lives on ChronometerStore so ticks do not redraw the file list.
    @EnvironmentObject private var chronometer: ChronometerStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Text(chronometer.stardate)
            .font(metrics.monoFont(8.5))
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .layoutPriority(1)
            .fixedSize(horizontal: false, vertical: true)
            .help("Live stardate clock")
            .onLiveClockTick { chronometer.refresh(at: $0) }
    }
}

struct LCARSSegmentControl: View {
    @Environment(\.lcarsMetrics) private var metrics
    let label: String
    let options: [String]
    let selection: String
    let activeColor: Color
    let inactiveColor: Color
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(2)) {
            Text(label)
                .font(metrics.font(6.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)

            HStack(spacing: metrics.scaled(3)) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == selection
                    Button(option) { onSelect(option) }
                        .buttonStyle(.plain)
                        .font(metrics.font(7.5, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.black)
                        .lineLimit(1)
                        .padding(.horizontal, metrics.scaled(7))
                        .padding(.vertical, metrics.scaled(3))
                        .background(isSelected ? activeColor : inactiveColor.opacity(0.55))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? Color.black.opacity(0.25) : Color.clear, lineWidth: 1)
                        )
                }
            }
        }
    }
}

struct LCARSSidebar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var dialogs: DialogAndContextController
    @EnvironmentObject private var collections: SidebarCollectionsController
    @Environment(\.lcarsMetrics) private var metrics

    private let locationColumns = [
        GridItem(.flexible(minimum: 44), spacing: 4),
        GridItem(.flexible(minimum: 44), spacing: 4),
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                HStack(spacing: metrics.scaled(4)) {
                    Button("PARENT") { browser.goUp() }
                        .buttonStyle(LCARSButtonStyle(color: LCARSColors.orange, compact: true))
                        .disabled(!browser.canGoUp)
                    Button("RESCAN") { browser.rescanDirectory() }
                        .buttonStyle(LCARSButtonStyle(color: LCARSColors.amber, compact: true))
                }

                HStack(spacing: metrics.scaled(4)) {
                    Button(navigation.dualPaneEnabled ? "DUAL ✓" : "DUAL") {
                        browser.toggleDualPane()
                    }
                    .buttonStyle(LCARSButtonStyle(
                        color: navigation.dualPaneEnabled ? LCARSColors.blue : LCARS.dim,
                        compact: true
                    ))
                    .help("Show primary and secondary sectors side by side")

                    Button("+ TAB") {
                        browser.newSectorTab()
                    }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.cyan, compact: true))
                    .disabled(!navigation.canAddSectorTab)
                    .help("Open a new sector tab (⌘T)")
                }

                HStack(spacing: metrics.scaled(4)) {
                    sectionLabel("LOCATIONS")
                    Spacer(minLength: 0)
                    Button("EDIT") { browser.showLocationsEditor() }
                        .buttonStyle(LCARSButtonStyle(color: LCARSColors.cyan, compact: true))
                }

                LazyVGrid(columns: locationColumns, spacing: metrics.scaled(4)) {
                    ForEach(Array(dialogs.locationShortcuts.enumerated()), id: \.element.id) { index, shortcut in
                        Button(shortcut.label) { browser.goTo(shortcut.url) }
                            .buttonStyle(LCARSButtonStyle(
                                color: LCARS.sidebarColors[index % LCARS.sidebarColors.count],
                                compact: true
                            ))
                            .fileEntryDrop(into: shortcut.url)
                            .onWindowRightClick { browser.showLocationContextMenu(for: shortcut, at: $0) }
                    }
                }

                sectionLabel("TRASH")
                HStack(spacing: metrics.scaled(4)) {
                    Button("BROWSE") { browser.goTo(browser.trashURL) }
                        .buttonStyle(LCARSButtonStyle(color: LCARSColors.red, compact: true))
                        .fileEntryDrop(into: browser.trashURL)
                    Button("EMPTY") { browser.requestEmptyTrash() }
                        .buttonStyle(LCARSButtonStyle(color: LCARSColors.salmon, compact: true))
                        .disabled(!browser.canEmptyTrash)
                }
                if browser.canEmptyTrash {
                    Text("\(browser.trashItemCount) ITEM(S)")
                        .font(metrics.font(8, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(LCARS.dim)
                        .padding(.leading, metrics.scaled(6))
                }

                sectionLabel("RECENT")
                if collections.recentFolders.isEmpty {
                    Text("NO RECENT")
                        .font(metrics.font(8, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(LCARS.dim)
                        .padding(.leading, metrics.scaled(6))
                } else {
                    ForEach(Array(collections.recentFolders.enumerated()), id: \.element.id) { index, folder in
                        Button(folder.label.uppercased()) { browser.goTo(folder.url) }
                            .buttonStyle(LCARSButtonStyle(
                                color: LCARS.sidebarColors[index % LCARS.sidebarColors.count],
                                compact: true
                            ))
                            .onWindowRightClick { browser.showRecentContextMenu(for: folder, at: $0) }
                    }
                }

                sectionLabel("PINNED")
                Button("+ PIN") { browser.requestAddPinnedDirectory() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.magenta, compact: true))
                    .help("Pin current folder or selected directory")

                if collections.pinnedDirectories.isEmpty {
                    Text("NO PINS")
                        .font(metrics.font(8, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(LCARS.dim)
                        .padding(.leading, metrics.scaled(6))
                } else {
                    ForEach(collections.pinnedDirectories) { pin in
                        Button(pin.label.uppercased()) { browser.goTo(pin.url) }
                            .buttonStyle(LCARSButtonStyle(color: LCARSColors.peach))
                            .fileEntryDrop(into: pin.url)
                            .onWindowRightClick { browser.showPinContextMenu(for: pin, at: $0) }
                    }
                }

                sectionLabel("FAVORITES")
                if collections.starredItems.isEmpty {
                    Text("NO FAVORITES")
                        .font(metrics.font(8, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(LCARS.dim)
                        .padding(.leading, metrics.scaled(6))
                } else {
                    ForEach(Array(collections.starredItems.enumerated()), id: \.element.id) { index, item in
                        Button(item.label.uppercased()) { browser.openStarredItem(item) }
                            .buttonStyle(LCARSButtonStyle(
                                color: LCARS.sidebarColors[(index + 2) % LCARS.sidebarColors.count],
                                compact: true
                            ))
                            .onWindowRightClick { browser.showStarredContextMenu(for: item, at: $0) }
                    }
                }

                sectionLabel("SYSTEMS")
                Button("ENGINEERING") { browser.showEngineeringDisplay() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.cyan))
                Button("SCHEMATIC") { browser.showEnterpriseSchematic() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.blue))

                sectionLabel("OPS")
                Button("TERMINAL") { browser.toggleTerminal() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.lavender))
                Button("FOLDER") { browser.requestNewFolder() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.salmon))
                Button("RENAME") { browser.requestRename() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.purple))
                    .disabled(!browser.canRename)
                Button("DELETE") { browser.requestDelete() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.red))
                    .disabled(!browser.hasSelection)
                Button("OPEN") { browser.openSelected() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.blue))
                    .disabled(!browser.hasSelection)
                Button("REVEAL") { browser.revealSelected() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.cyan))
                    .disabled(!browser.hasSelection)
                Button("PREVIEW") { browser.previewSelected() }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.lavender))
                    .disabled(!browser.canPreviewSelection)
            }
            .padding(.leading, metrics.scaled(8))
            .padding(.bottom, metrics.scaled(4))
            .frame(width: metrics.sidebarWidth - metrics.scaled(8))
        }
        .frame(width: metrics.sidebarWidth)
        .frame(maxHeight: .infinity)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(metrics.font(8, weight: .medium))
            .tracking(1.8)
            .foregroundStyle(LCARS.dim)
            .padding(.leading, metrics.scaled(4))
            .padding(.top, metrics.scaled(4))
    }
}

struct ShipInsignia: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Button {
            browser.showEnterpriseSchematic()
        } label: {
            VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                Text("USS ENTERPRISE")
                    .font(metrics.font(10, weight: .bold))
                    .tracking(0.5)
                Text("NCC-1701-D")
                    .font(metrics.font(11, weight: .bold))
                    .tracking(1.0)
            }
            .foregroundStyle(.black)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: true, vertical: true)
            .padding(.horizontal, metrics.scaled(14))
            .padding(.vertical, metrics.scaled(8))
            .background(LCARSColors.blue, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("View vessel schematic")
    }
}

struct LCARSFooter: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(alignment: .bottom, spacing: metrics.scaled(6)) {
            ShipInsignia()
                .frame(width: metrics.sidebarWidth, alignment: .leading)

            HStack(spacing: metrics.scaled(8)) {
                Text(browser.statusMessage)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if metrics.showEntryCount {
                    Text(navigation.dualPaneEnabled
                        ? "\(navigation.displayedEntries(for: .primary).count)/\(navigation.displayedEntries(for: .secondary).count)"
                        : "\(navigation.displayedEntries(for: navigation.activePane).count)")
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .font(metrics.font(9, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(.black)
            .padding(.horizontal, metrics.scaled(14))
            .padding(.vertical, metrics.scaled(8))
            .frame(maxWidth: .infinity)
            .background(interfaceSettings.alertMode.footerBarColor, in: Capsule())
        }
        .padding(.leading, metrics.scaled(8))
        .padding(.trailing, metrics.scaled(8))
        .padding(.bottom, metrics.scaled(6))
        .overlay {
            Rectangle()
                .fill(interfaceSettings.alertMode.chromeTint)
                .allowsHitTesting(false)
        }
    }
}

struct LCARSInputDialog: View {
    @Environment(\.lcarsMetrics) private var metrics
    let title: String
    let label: String
    @Binding var text: String
    let confirmTitle: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.amber)

            VStack(alignment: .leading, spacing: metrics.scaled(6)) {
                Text(label)
                    .font(metrics.font(9))
                    .tracking(1.2)
                    .foregroundStyle(LCARS.dim)

                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(metrics.font(12))
                    .padding(metrics.scaled(8))
                    .background(Color(white: 0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.scaled(10))
                            .stroke(LCARSColors.orange, lineWidth: 2)
                    )
                    .onSubmit(onConfirm)
            }
            .padding(metrics.scaled(14))

            HStack {
                Spacer()
                Button("CANCEL", action: onCancel)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.amber, lineWidth: 2)
        )
    }
}

struct LCARSFileInfoDialog: View {
    @Environment(\.lcarsMetrics) private var metrics
    let report: FileInfoReport
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("FILE INFO — \(report.title.uppercased())")
                .font(metrics.font(11, weight: .bold))
                .tracking(1)
                .foregroundStyle(.black)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.amber)

            ScrollView {
                VStack(alignment: .leading, spacing: metrics.scaled(8)) {
                    ForEach(report.lines) { line in
                        VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                            Text(line.label)
                                .font(metrics.font(8, weight: .bold))
                                .tracking(1)
                                .foregroundStyle(LCARS.dim)

                            Text(line.value)
                                .font(metrics.monoFont(line.label == "PATH" ? 8 : 9))
                                .foregroundStyle(LCARSColors.peach)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(metrics.scaled(14))
            }
            .frame(maxHeight: metrics.scaled(320))

            HStack {
                Spacer()
                Button("CLOSE", action: onClose)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.amber, lineWidth: 2)
        )
        .textCase(.uppercase)
    }
}

struct LCARSConfirmDialog: View {
    @Environment(\.lcarsMetrics) private var metrics
    let title: String
    let message: String
    var confirmTitle: String = "YES — DELETE"
    var confirmColor: Color = LCARSColors.red
    var secondaryTitle: String? = nil
    var secondaryColor: Color = LCARSColors.salmon
    var cancelTitle: String = "CANCEL"
    let onConfirm: () -> Void
    var onSecondary: (() -> Void)? = nil
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.amber)

            Text(message)
                .font(metrics.font(10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(LCARSColors.peach)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(metrics.scaled(14))

            VStack(spacing: metrics.scaled(6)) {
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(LCARSToolbarButtonStyle(color: confirmColor))
                    .frame(maxWidth: .infinity)
                if let secondaryTitle, let onSecondary {
                    Button(secondaryTitle, action: onSecondary)
                        .buttonStyle(LCARSToolbarButtonStyle(color: secondaryColor))
                        .frame(maxWidth: .infinity)
                }
                Button(cancelTitle, action: onCancel)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.amber, lineWidth: 2)
        )
    }
}