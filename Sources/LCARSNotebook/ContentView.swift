import LCARSControls
import LCARSChronometry
import SwiftUI

struct ContentView: View {
    @StateObject private var store = NotebookStation.library
    @ObservedObject private var audio = AudioLogSession.shared
    @State private var metrics = LCARSMetrics(size: CGSize(width: 1180, height: 760))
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

                        HStack(alignment: .top, spacing: metrics.scaled(8)) {
                            NoteIndexView(store: store, searchFocused: $searchFocused)
                            NoteEditorView(store: store)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        footerBar
                            .frame(height: metrics.footerHeight)
                    }
                    .padding(.trailing, metrics.scaled(8))
                    .padding(.bottom, metrics.scaled(8))
                }
                .background(LCARS.black)

                LCARSDialogHost(store: store)
                VisualViewerOverlay()
            }
            .onLiveClockTick { store.refreshChronometer(at: $0) }
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsControlMetrics, LCARSControlMetrics(
                scale: metrics.scale, railLabelMinimumScale: 0.55, captionColor: LCARS.dim
            ))
            .onAppear { metrics = proposed }
            .onDisappear {
                if audio.isRecording { store.finishAudioLog() }
                audio.stopPlayback()
                VisualViewer.shared.close()
                store.flushPendingChanges()
            }
            .onChange(of: geo.size) { newSize in
                let next = LCARSMetrics(size: newSize)
                if next.exceedsResizeThreshold(from: metrics, dimensionTolerance: 16) {
                    metrics = next
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsNotebookAction)) { note in
                handleAction(note.object as? String)
            }
            .onChange(of: audio.lastError) { error in
                if let error { store.flash(error) }
            }
            .onChange(of: audio.isRecording) { recording in
                if recording { store.flash("AUDIO LOG RECORDING") }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            LCARSRailHeading(color: LCARSColors.orange, elbowRadius: metrics.elbowRadius)

            Capsule()
                .fill(LCARSColors.orange)
                .frame(height: metrics.scaled(8))
                .padding(.trailing, metrics.scaled(16))

            Button("NEW LOG") { store.createNote() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.orange))
                .help("New record (⌘N)")

            Button("NEW PAD") { store.beginNewNotebook() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.amber))
                .help("New notebook (⇧⌘N)")

            LCARSBar(color: LCARS.dim, height: 7, label: "218")

            Text("LIBRARY")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))
                .padding(.top, metrics.scaled(2))

            Button("ALL") { store.setFilter(.all) }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.peach, active: store.filter == .all))
            Button("PINNED") { store.setFilter(.pinned) }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.cyan, active: store.filter == .pinned))

            LCARSBar(color: LCARSColors.salmon, height: 7, label: "\(store.notebooks.count)")

            Text("PADS")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))

            ScrollView {
                VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                    ForEach(store.notebooks) { notebook in
                        Button(notebook.displayName) {
                            store.setFilter(.notebook(notebook.id))
                        }
                        .buttonStyle(LCARSRailButtonStyle(
                            color: LCARS.notebookColor(at: notebook.colorIndex),
                            active: store.filter == .notebook(notebook.id)
                        ))
                        .contextMenu {
                            Button("Open") { store.setFilter(.notebook(notebook.id)) }
                            Button("Redesignate…") {
                                store.setFilter(.notebook(notebook.id))
                                store.beginRenameSelectedNotebook()
                            }
                            Divider()
                            Button("Purge Pad…", role: .destructive) {
                                store.setFilter(.notebook(notebook.id))
                                store.requestDeleteSelectedNotebook()
                            }
                        }
                    }
                }
            }

            if store.selectedNotebook != nil {
                HStack(spacing: metrics.scaled(4)) {
                    Button("RENAME") { store.beginRenameSelectedNotebook() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                    Button("PURGE") { store.requestDeleteSelectedNotebook() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
                }
            }

            LCARSBar(color: LCARSColors.purple, height: 7, label: "47")

            Text("DISPLAY")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))

            ForEach(EditorMode.allCases) { mode in
                Button(mode.rawValue) { store.setEditorMode(mode) }
                    .buttonStyle(LCARSRailButtonStyle(
                        color: modeColor(mode),
                        active: store.editorMode == mode
                    ))
            }

            Button("IMAGE") { store.attachImagesFromPanel() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.salmon))
                .help("Attach visual (⌘I)")
            Button(audio.isRecording ? "STOP LOG" : "LOG") { store.toggleAudioLog() }
                .buttonStyle(LCARSRailButtonStyle(color: audio.isRecording ? LCARS.alertRed : LCARSColors.lavender))
                .help("Record audio log (⌘R)")
                .contextMenu {
                    Button("Record Audio Log") { store.toggleAudioLog() }
                    Button("Receive Audio File…") { store.attachAudioFromPanel() }
                }
            Button("TRANSMIT") { store.exportSelected() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.blue))
                .help("Export markdown (⌘E)")
            Button("HTML") { store.exportSelectedHTML() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.cyan))
                .help("Export HTML (⇧⌘E)")
                .contextMenu {
                    Button("Transmit Record as HTML") { store.exportSelectedHTML() }
                    Button("Transmit Visible as HTML") { store.exportVisibleHTML() }
                }
            Button("RECEIVE") { store.importMarkdown() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.lavender))
                .help("Import markdown (⌘O)")
            Button("COMMS") { store.beginImportMessages() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.magenta))
                .help("Import Messages conversations (⇧⌘O)")
            Button("REVEAL") { store.revealLibrary() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.peach))
                .help("Show library folder")
            Button("RECLAIM") { store.beginReclaimStorage() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.salmon))
                .help("Find and purge unused media (⌥⌘R)")

            LCARSBar(color: LCARS.dim, height: 7, label: store.stardateMode.rawValue)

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
        LCARSStationHeader(title: "LIBRARY", elbowColor: LCARSColors.orange) {
            LCARSHeaderPath(headerPath)

            if !metrics.compact {
                LCARSHeaderStardate(store.stardateText) {
                    store.cycleStardateMode()
                }
            }

            LCARSHeaderStatus(store.storageMode.rawValue, color: storageColor)
                .help(store.storageMode == .iCloud
                      ? "Records live in iCloud Drive"
                      : (store.storageMode == .acquiring
                         ? "Downloading library from iCloud"
                         : "Records stored on this Mac"))
        }
    }

    private var footerBar: some View {
        LCARSOperationsFooter(
            status: audio.isRecording ? "RECORDING  \(audio.formattedElapsed)" : store.statusMessage,
            statusColor: audio.isRecording ? LCARS.alertRed : LCARSColors.amber,
            elbowRadius: metrics.elbowRadius,
            earthTime: store.earthTimeText
        ) {
            Text(store.isComposing ? "COMPOSE" : "VIEW LOCK")
                .font(metrics.font(7, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(8))
                .background(store.isComposing ? LCARSColors.orange : LCARSColors.cyan, in: Capsule())

            Spacer(minLength: 0)

            Text("\(store.totalNoteCount) RECORDS")
                .font(metrics.monoFont(8, weight: .semibold))
                .foregroundStyle(LCARSColors.lavender)

            Text("\(store.pinnedCount) PINNED")
                .font(metrics.monoFont(8, weight: .semibold))
                .foregroundStyle(LCARSColors.cyan)

            if let visuals = store.selectedNote?.visualCount, visuals > 0 {
                Text("\(visuals) VIS")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.orange)
            }

            Text("TYPE \(Int(store.fontSize))")
                .font(metrics.monoFont(8, weight: .semibold))
                .foregroundStyle(LCARSColors.peach)
        }
    }

    private var headerPath: String {
        let pad: String
        switch store.filter {
        case .all: pad = "ALL PADS"
        case .pinned: pad = "PINNED"
        case .notebook:
            pad = store.selectedNotebook?.displayName ?? "PAD"
        }
        if let note = store.selectedNote {
            return "\(pad)  /  \(note.displayTitle.uppercased())"
        }
        return pad
    }

    private var storageColor: Color {
        switch store.storageMode {
        case .iCloud: return LCARSColors.cyan
        case .acquiring: return LCARS.alertYellow
        case .local: return LCARSColors.salmon
        }
    }

    private func modeColor(_ mode: EditorMode) -> Color {
        switch mode {
        case .compose: return LCARSColors.orange
        case .view: return LCARSColors.cyan
        }
    }

    private func handleAction(_ raw: String?) {
        guard let raw, let action = LCARSNotebookAction(rawValue: raw) else { return }
        switch action {
        case .newNote: store.createNote()
        case .newNotebook: store.beginNewNotebook()
        case .duplicate: store.duplicateSelected()
        case .deleteNote: store.requestDeleteSelected()
        case .togglePin: store.togglePin()
        case .focusSearch: searchFocused = true
        case .compose: store.beginComposing()
        case .view: store.beginViewing()
        case .export: store.exportSelected()
        case .exportHTML: store.exportSelectedHTML()
        case .exportVisibleHTML: store.exportVisibleHTML()
        case .importFile: store.importMarkdown()
        case .importMessages: store.beginImportMessages()
        case .attachImage: store.attachImagesFromPanel()
        case .recordAudio: store.toggleAudioLog()
        case .attachAudio: store.attachAudioFromPanel()
        case .revealLibrary: store.revealLibrary()
        case .reclaimStorage: store.beginReclaimStorage()
        case .fontPlus: store.adjustFont(1)
        case .fontMinus: store.adjustFont(-1)
        case .nextNote: store.selectNeighbor(offset: 1)
        case .prevNote: store.selectNeighbor(offset: -1)
        case .toggleStardateMode: store.cycleStardateMode()
        case .toggleUTC: store.toggleUTC()
        }
    }
}
