import LCARSControls
import LCARSChronometry
import SwiftUI

struct ContentView: View {
    @StateObject private var store = MailStation.mailbox
    @State private var metrics = LCARSMetrics(size: CGSize(width: 1280, height: 800))
    @FocusState private var searchFocused: Bool

    var body: some View {
        GeometryReader { geo in
            let proposed = LCARSMetrics(size: geo.size)
            ZStack {
                HStack(spacing: metrics.scaled(6)) {
                    sidebar
                        .frame(width: metrics.sidebarWidth)

                    VStack(spacing: metrics.scaled(6)) {
                        headerBar
                            .frame(height: metrics.headerHeight)

                        Group {
                            if store.pane == .roster {
                                ContactsView(store: store, roster: store.roster)
                            } else {
                                HStack(alignment: .top, spacing: metrics.scaled(8)) {
                                    MessageListView(store: store, searchFocused: $searchFocused)
                                        .frame(width: metrics.listWidth)
                                    MessageReaderView(store: store)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        footerBar
                            .frame(height: metrics.footerHeight)
                    }
                    .padding(.trailing, metrics.scaled(8))
                    .padding(.bottom, metrics.scaled(8))
                }
                .background(LCARS.black)

                MailDialogHost(store: store)
                if store.compose != nil, store.pane == .mail {
                    ComposeView(store: store)
                }
            }
            .onLiveClockTick { store.now = $0 }
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsControlMetrics, LCARSControlMetrics(
                scale: metrics.scale, railLabelMinimumScale: 0.5, captionColor: LCARS.dim
            ))
            .onAppear { metrics = proposed }
            .onChange(of: geo.size) { newSize in
                let next = LCARSMetrics(size: newSize)
                if next.exceedsResizeThreshold(from: metrics, dimensionTolerance: 16) {
                    metrics = next
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsMailAction)) { note in
                if (note.object as? String) == MailAction.focusSearch.rawValue {
                    searchFocused = true
                } else {
                    store.handleAction(note.object as? String)
                }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            LCARSRailHeading(color: headerElbowColor, elbowRadius: metrics.elbowRadius)

            Capsule()
                .fill(headerElbowColor)
                .frame(height: metrics.scaled(8))
                .padding(.trailing, metrics.scaled(16))

            Button("TRANSMIT") { store.beginCompose(.new) }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.orange))
                .help("New transmission (⌘N)")

            Button("REPLY") { store.beginCompose(.reply) }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.amber, active: store.selectedHeader != nil))
                .help("Reply (⌘R)")

            Button("RELAY") { store.beginCompose(.forward) }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.peach, active: store.selectedHeader != nil))
                .help("Forward (⌘J)")

            Button(store.isBusy ? "SCANNING" : "SYNC") {
                Task { await store.sync() }
            }
            .buttonStyle(LCARSRailButtonStyle(color: store.isBusy ? LCARS.alertYellow : LCARSColors.cyan))
            .help("Synchronize (⌘L)")

            Button("PURGE ALL") { store.requestPurgeAll() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.salmon, active: !store.headers.isEmpty))
                .help("Purge every transmission in this sector (⇧⌘⌫)")

            Button("EMPTY TRASH") { store.requestEmptyTrash() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.red, active: store.trashFolder != nil))
                .help("Permanently empty trash")

            Button("EMPTY SPAM") { store.requestEmptySpam() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.magenta, active: store.spamFolder != nil))
                .help("Permanently empty spam")

            LCARSBar(color: LCARS.dim, height: 7, label: "218")

            Text("STATION")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))

            ForEach(store.accounts) { account in
                Button(account.shortLabel) {
                    Task { await store.selectAccount(account) }
                }
                .buttonStyle(LCARSRailButtonStyle(
                    color: account.isDemo ? LCARSColors.lavender : LCARSColors.blue,
                    active: store.selectedAccountID == account.id
                ))
            }

            HStack(spacing: metrics.scaled(4)) {
                Button("ADD") { store.beginAddAccount() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                Button("EDIT") { store.beginEditAccount() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber, compact: true))
            }

            LCARSBar(color: LCARSColors.salmon, height: 7, label: "\(store.folders.count)")

            Text("SECTORS")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))

            ScrollView {
                VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                    ForEach(store.folders) { folder in
                        Button {
                            Task { await store.selectFolder(folder) }
                        } label: {
                            HStack(spacing: 4) {
                                Text(folder.railLabel)
                                if folder.unseen > 0 {
                                    Text("\(folder.unseen)")
                                        .font(metrics.font(7, weight: .bold))
                                }
                            }
                        }
                        .buttonStyle(LCARSRailButtonStyle(
                            color: LCARS.folderColor(folder.role),
                            active: store.selectedFolderPath == folder.path
                        ))
                    }
                }
            }

            LCARSBar(color: LCARSColors.purple, height: 7, label: "47")

            LCARSSegmentControl(
                label: "STATION",
                options: StationPane.allCases.map(\.rawValue),
                selection: store.pane.rawValue,
                activeColor: LCARSColors.lavender,
                inactiveColor: LCARSColors.peach
            ) { label in
                if let pane = StationPane(rawValue: label) {
                    store.setPane(pane)
                }
            }

            if store.pane == .roster {
                Button("NEW") { store.createContact() }
                    .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.orange))
                    .help("New personnel record (⌘N)")
                Button("MACOS") { Task { await store.importMacOSContacts() } }
                    .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.cyan))
                    .help("Import from macOS Contacts")
                Button("RECEIVE") { store.importContactFiles() }
                    .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.blue))
                    .help("Import vCard or CSV")
                Button("VCARD") { store.exportSelectedContact() }
                    .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.peach))
                    .help("Export selected or visible roster as vCard")
                Button("ORIGIN") { store.addOriginAsContact() }
                    .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.amber, active: store.selectedHeader != nil))
                    .help("Store the current transmission origin")
            }

            LCARSSegmentControl(
                label: "READOUT",
                options: ReaderMode.allCases.map(\.rawValue),
                selection: store.readerMode.rawValue,
                activeColor: LCARSColors.cyan,
                inactiveColor: LCARSColors.peach
            ) { label in
                if let mode = ReaderMode(rawValue: label) {
                    store.readerMode = mode
                }
            }

            LCARSStardateModeControl(mode: store.stardateMode) {
                store.setStardateMode($0)
            }

            LCARSChronometerControl(useUTC: store.useUTC) {
                store.setUseUTC($0)
            }

            LCARSRailTail()
        }
        .padding(.leading, metrics.scaled(6))
        .padding(.trailing, metrics.scaled(2))
        .background(LCARS.panel)
    }

    // MARK: - Header / footer

    private var headerBar: some View {
        LCARSStationHeader(
            title: store.pane == .roster ? "ROSTER" : "COMMS",
            elbowColor: headerElbowColor,
            titleColor: store.pane == .roster ? LCARSColors.lavender : LCARSColors.peach
        ) {
            LCARSHeaderPath(store.headerPath, minimumScale: 0.55)

            if !metrics.compact {
                LCARSHeaderStardate(store.stardateText) {
                    store.cycleStardateMode()
                }
            }

            LCARSHeaderStatus(store.linkState.rawValue, color: linkColor)
        }
    }

    private var footerBar: some View {
        LCARSOperationsFooter(
            status: store.flashCopied ? "COPIED TO BUFFER" : store.statusMessage,
            statusColor: store.linkState == .alert ? LCARS.alertRed : LCARSColors.amber,
            elbowRadius: metrics.elbowRadius,
            earthTime: store.earthTimeText
        ) {
            Spacer(minLength: 0)

            if store.pane == .roster {
                Text("\(store.roster.visible.count) PERSONNEL")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.lavender)
            } else {
                Text("\(store.visibleHeaders.count) TX")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.lavender)

                Text("\(store.unreadCount) UNREAD")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(store.unreadCount > 0 ? LCARSColors.orange : LCARSColors.cyan)

                Text("\(store.flaggedCount) FLAG")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.magenta)
            }
        }
    }

    private var headerElbowColor: Color {
        switch store.linkState {
        case .alert: return LCARS.alertRed
        case .acquiring: return LCARS.alertYellow
        default: return LCARSColors.orange
        }
    }

    private var linkColor: Color {
        switch store.linkState {
        case .demo: return LCARSColors.lavender
        case .offline: return LCARSColors.salmon
        case .acquiring: return LCARS.alertYellow
        case .linked: return LCARSColors.cyan
        case .alert: return LCARS.alertRed
        }
    }
}
