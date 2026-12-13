import LCARSControls
import AppKit
import SwiftUI

struct NoteIndexView: View {
    @ObservedObject var store: LibraryStore
    @Environment(\.lcarsMetrics) private var metrics
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            HStack(spacing: metrics.scaled(6)) {
                Text("INDEX")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.blue, in: Capsule())

                Text("\(store.visibleNotes.count)")
                    .font(metrics.monoFont(9, weight: .bold))
                    .foregroundStyle(LCARSColors.cyan)

                Spacer(minLength: 0)

                Menu {
                    ForEach(NoteSort.allCases) { option in
                        Button(option.rawValue) { store.setSort(option) }
                    }
                } label: {
                    Text(store.sort.rawValue)
                        .font(metrics.font(7.5, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(8))
                        .padding(.vertical, metrics.scaled(3))
                        .background(LCARSColors.peach, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .help("Sort index")
            }

            searchField

            if store.visibleNotes.isEmpty {
                emptyIndex
            } else {
                ScrollView {
                    LazyVStack(spacing: metrics.scaled(4)) {
                        ForEach(Array(store.visibleNotes.enumerated()), id: \.element.id) { index, note in
                            noteRow(note, stripe: LCARS.notebookColors[index % LCARS.notebookColors.count])
                        }
                    }
                    .padding(.bottom, metrics.scaled(8))
                }
            }
        }
        .padding(.top, metrics.scaled(4))
        .padding(.trailing, metrics.scaled(4))
        .frame(width: metrics.listWidth)
    }

    private var searchField: some View {
        HStack(spacing: metrics.scaled(6)) {
            Text("SCAN")
                .font(metrics.font(7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(8))
                .padding(.vertical, metrics.scaled(5))
                .background(LCARSColors.amber, in: Capsule())

            TextField("QUERY", text: $store.searchText)
                .textFieldStyle(.plain)
                .font(metrics.font(11, weight: .semibold))
                .foregroundStyle(LCARSColors.amber)
                .focused(searchFocused)
                .onChange(of: store.searchText) { _ in
                    if let first = store.visibleNotes.first,
                       store.selectedNote.map({ !$0.matches(store.searchText) }) ?? true {
                        store.selectNote(id: first.id)
                    }
                }
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(4))
        .background(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .stroke(LCARSColors.amber.opacity(0.45), lineWidth: 1)
        )
    }

    private var emptyIndex: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(8)) {
            Text(store.searchText.isEmpty ? "NO RECORDS IN THIS PAD" : "SCAN RETURNED ZERO")
                .font(metrics.font(9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
            if store.searchText.isEmpty {
                Button("NEW LOG") { store.createNote() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange, compact: true))
            }
            Spacer()
        }
        .padding(.top, metrics.scaled(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func noteRow(_ note: Note, stripe: Color) -> some View {
        let selected = note.id == store.selectedNoteID
        return Button {
            store.selectNote(id: note.id)
        } label: {
            HStack(alignment: .top, spacing: metrics.scaled(8)) {
                Capsule()
                    .fill(note.pinned ? LCARSColors.cyan : stripe)
                    .frame(width: metrics.scaled(6))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: metrics.scaled(6)) {
                        Text(note.displayTitle)
                            .font(metrics.font(11, weight: .bold))
                            .foregroundStyle(selected ? .black : LCARSColors.peach)
                            .lineLimit(1)
                        if note.pinned {
                            Text("PIN")
                                .font(metrics.font(6.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, metrics.scaled(5))
                                .background(LCARSColors.cyan, in: Capsule())
                        }
                        if note.audioCount > 0 {
                            Text("LOG")
                                .font(metrics.font(6.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, metrics.scaled(5))
                                .background(LCARSColors.lavender, in: Capsule())
                        }
                        if note.visualCount > 0 {
                            Text("VIS")
                                .font(metrics.font(6.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, metrics.scaled(5))
                                .background(LCARSColors.orange, in: Capsule())
                        }
                        if let ledger = note.ledger {
                            Text(ledger.formattedTotal)
                                .font(metrics.font(6.5, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, metrics.scaled(5))
                                .background(LCARSColors.amber, in: Capsule())
                        }
                    }
                    Text(note.preview.isEmpty ? "EMPTY BUFFER" : note.preview)
                        .font(metrics.font(8.5, weight: .medium))
                        .foregroundStyle(selected ? .black.opacity(0.7) : LCARS.dim)
                        .lineLimit(2)
                    HStack(spacing: metrics.scaled(6)) {
                        Text("SD \(NotebookStardate.short(from: note.updatedAt))")
                            .font(metrics.monoFont(7.5, weight: .semibold))
                            .foregroundStyle(selected ? .black.opacity(0.65) : LCARSColors.lavender.opacity(0.8))
                        if let notebook = store.notebook(for: note), store.filter == .all || store.filter == .pinned {
                            Text(notebook.displayName)
                                .font(metrics.font(6.5, weight: .bold))
                                .foregroundStyle(selected ? .black.opacity(0.6) : LCARS.notebookColor(at: notebook.colorIndex))
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, metrics.scaled(8))
            .padding(.vertical, metrics.scaled(7))
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: metrics.scaled(14),
                    topTrailingRadius: metrics.scaled(14)
                )
                .fill(selected ? stripe : LCARS.well)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(note.pinned ? "Unpin" : "Pin") { store.togglePin(id: note.id) }
            Button("Replicate") {
                store.selectNote(id: note.id)
                store.duplicateSelected()
            }
            Divider()
            Button("Purge…", role: .destructive) {
                store.selectNote(id: note.id)
                store.requestDeleteSelected()
            }
        }
    }
}

struct NoteEditorView: View {
    @ObservedObject var store: LibraryStore
    @ObservedObject private var audio = AudioLogSession.shared
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            if let note = store.selectedNote {
                header(note)
                tagsRow(note)
                editorBody(note)
            } else {
                emptyEditor
            }
        }
        .padding(.top, metrics.scaled(4))
        .padding(.trailing, metrics.scaled(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: [.image, .fileURL], isTargeted: nil) { providers in
            store.handleDroppedProviders(providers)
        }
    }

    private func header(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            HStack(spacing: metrics.scaled(6)) {
                Text("RECORD")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.orange, in: Capsule())

                if let notebook = store.notebook(for: note) {
                    Text(notebook.displayName)
                        .font(metrics.font(8, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(10))
                        .padding(.vertical, metrics.scaled(4))
                        .background(LCARS.notebookColor(at: notebook.colorIndex), in: Capsule())
                }

                Spacer(minLength: 0)

                Button(store.isComposing ? "VIEW" : "COMPOSE") {
                    if store.isComposing { store.beginViewing() } else { store.beginComposing() }
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: store.isComposing ? LCARSColors.cyan : LCARSColors.orange, compact: true))
                .help(store.isComposing ? "Lock record (⌘2)" : "Edit record (⌘1)")

                Button(note.pinned ? "UNPIN" : "PIN") { store.togglePin() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: note.pinned ? LCARSColors.cyan : LCARSColors.lavender, compact: true))
                Button("REPLICATE") { store.duplicateSelected() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue, compact: true))
                if store.isComposing {
                    Button("IMAGE") { store.attachImagesFromPanel() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange, compact: true))
                        .help("Attach visual (⌘I)")
                    Button("TABLE") { store.insertTable() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue, compact: true))
                        .help("Insert markdown table")
                    Button("TASK") { store.insertChecklist() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                        .help("Insert checklist item")
                    Button(audio.isRecording ? "STOP" : "LOG") { store.toggleAudioLog() }
                        .buttonStyle(LCARSToolbarButtonStyle(
                            color: audio.isRecording ? LCARS.alertRed : LCARSColors.lavender,
                            compact: true
                        ))
                        .help("Record audio log (⌘R)")
                }
                Button("PURGE") { store.requestDeleteSelected() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
            }

            if store.isComposing {
                TextField("TITLE", text: Binding(
                    get: { store.selectedNote?.title ?? "" },
                    set: { store.updateSelectedTitle($0) }
                ))
                .textFieldStyle(.plain)
                .font(metrics.font(20, weight: .bold))
                .foregroundStyle(LCARSColors.amber)
                .help("Record title")
            } else {
                Text(note.displayTitle)
                    .font(metrics.font(20, weight: .bold))
                    .foregroundStyle(LCARSColors.amber)
            }

            HStack(spacing: metrics.scaled(12)) {
                Text("OPENED  \(NotebookStardate.short(from: note.createdAt))")
                Text("REVISED  \(NotebookStardate.short(from: note.updatedAt))")
                Text("\(note.wordCount) WORDS")
                if note.visualCount > 0 {
                    Text("\(note.visualCount) VISUAL\(note.visualCount == 1 ? "" : "S")")
                }
                if note.audioCount > 0 {
                    Text("\(note.audioCount) LOG\(note.audioCount == 1 ? "" : "S")")
                }
                if let ledger = note.ledger {
                    Text("\(ledger.isSingleResult ? "RESULT" : "TOTAL")  \(ledger.formattedTotal)")
                        .foregroundStyle(LCARSColors.amber)
                }
            }
            .font(metrics.monoFont(8, weight: .semibold))
            .foregroundStyle(LCARS.dim)
        }
    }

    private func tagsRow(_ note: Note) -> some View {
        HStack(spacing: metrics.scaled(5)) {
            Text("TAGS")
                .font(metrics.font(7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)

            ForEach(note.tags, id: \.self) { tag in
                if store.isComposing {
                    Button {
                        store.removeTag(tag)
                    } label: {
                        tagCapsule(tag)
                    }
                    .buttonStyle(.plain)
                    .help("Remove \(tag)")
                } else {
                    tagCapsule(tag)
                }
            }

            if store.isComposing {
                TextField("ADD", text: $store.tagDraft)
                    .textFieldStyle(.plain)
                    .font(metrics.font(9, weight: .bold))
                    .foregroundStyle(LCARSColors.peach)
                    .frame(maxWidth: metrics.scaled(110))
                    .onSubmit { store.addTag(store.tagDraft) }

                if !store.tagDraft.isEmpty {
                    Button("SET") { store.addTag(store.tagDraft) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple, compact: true))
                }
            }

            Spacer(minLength: 0)

            if store.isComposing && store.notebooks.count > 1 {
                Menu {
                    ForEach(store.notebooks) { notebook in
                        Button(notebook.displayName) {
                            store.moveSelected(to: notebook.id)
                        }
                    }
                } label: {
                    Text("MOVE")
                        .font(metrics.font(7.5, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(8))
                        .padding(.vertical, metrics.scaled(3))
                        .background(LCARSColors.peach, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .help("Transfer to another pad")
            }
        }
    }

    private func tagCapsule(_ tag: String) -> some View {
        Text(tag)
            .font(metrics.font(7.5, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(.black)
            .padding(.horizontal, metrics.scaled(8))
            .padding(.vertical, metrics.scaled(3))
            .background(LCARSColors.magenta, in: Capsule())
    }

    @ViewBuilder
    private func editorBody(_ note: Note) -> some View {
        if store.isComposing {
            composePane(note)
        } else {
            previewPane(note)
        }
    }

    private func composePane(_ note: Note) -> some View {
        LCARSTextEditor(
            text: Binding(
                get: { store.selectedNote?.body ?? "" },
                set: { store.updateSelectedBody($0) }
            ),
            noteID: note.id,
            fontSize: store.fontSize,
            importImages: { store.markdownForImportedSources($0) }
        )
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(LCARSColors.orange.opacity(0.45), lineWidth: 1.5)
        )
    }

    private func previewPane(_ note: Note) -> some View {
        ScrollView {
            MarkdownPreview(
                source: note.body,
                baseSize: store.fontSize,
                onToggleChecklist: { store.toggleChecklist(at: $0) }
            )
                .padding(metrics.scaled(14))
        }
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(LCARSColors.cyan.opacity(0.35), lineWidth: 1.5)
        )
    }

    private var emptyEditor: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(10)) {
            Text("NO RECORD SELECTED")
                .font(metrics.font(16, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(LCARSColors.orange)
            Text("Open a log from the index or authorize a new record.")
                .font(metrics.font(11, weight: .medium))
                .foregroundStyle(LCARSColors.peach)
            Button("NEW LOG") { store.createNote() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            Spacer()
        }
        .padding(metrics.scaled(20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
    }
}

struct LCARSTextEditor: NSViewRepresentable {
    @Binding var text: String
    var noteID: UUID
    var fontSize: Double
    var importImages: ([ImageImportSource]) -> [String]

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay

        let textView = LCARSNSTextView()
        textView.delegate = context.coordinator
        textView.importImages = importImages
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.backgroundColor = NSColor(srgbRed: 0.02, green: 0.03, blue: 0.05, alpha: 1)
        textView.insertionPointColor = NSColor(srgbRed: 0.4, green: 0.8, blue: 1.0, alpha: 1)
        textView.textColor = NSColor(srgbRed: 1.0, green: 0.8, blue: 0.4, alpha: 1)
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor(srgbRed: 1.0, green: 0.6, blue: 0.0, alpha: 0.45),
            .foregroundColor: NSColor.black,
        ]
        textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: .greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.drawsBackground = true
        context.coordinator.observeInserts(on: textView)

        scroll.documentView = textView
        context.coordinator.noteID = noteID
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? LCARSNSTextView else { return }
        textView.importImages = importImages
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
        if textView.font != font {
            textView.font = font
        }
        if context.coordinator.noteID != noteID {
            context.coordinator.noteID = noteID
            if textView.string != text {
                textView.string = text
            }
            return
        }
        if textView.string != text, context.coordinator.isApplyingExternal {
            textView.string = text
        } else if textView.string != text, !context.coordinator.isEditing {
            textView.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LCARSTextEditor
        var noteID: UUID?
        var isEditing = false
        var isApplyingExternal = false

        init(_ parent: LCARSTextEditor) {
            self.parent = parent
        }

        func textDidBeginEditing(_ notification: Notification) {
            isEditing = true
        }

        func textDidEndEditing(_ notification: Notification) {
            isEditing = false
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }

        func observeInserts(on textView: LCARSNSTextView) {
            insertObserver = NotificationCenter.default.addObserver(
                forName: .lcarsNotebookInsertText,
                object: nil,
                queue: .main
            ) { [weak textView] note in
                guard let request = note.object as? LCARSInsertTextRequest,
                      let textView, textView.window != nil else { return }
                textView.insertImageMarkdown(request.text)
                request.accepted = true
            }
        }

        private var insertObserver: NSObjectProtocol?

        deinit {
            if let insertObserver {
                NotificationCenter.default.removeObserver(insertObserver)
            }
        }
    }
}

final class LCARSNSTextView: NSTextView {
    var importImages: (([ImageImportSource]) -> [String])?

    override var acceptsFirstResponder: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Let menu shortcuts (⌘N, ⌘F, …) pass through when they are not text commands.
        if event.modifierFlags.contains(.command) {
            let chars = event.charactersIgnoringModifiers ?? ""
            if ["n", "e", "o", "p", "i", "r", "1", "2", "3", "[", "]", "+", "=", "-", "d", "u"].contains(chars) {
                return false
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func paste(_ sender: Any?) {
        if insertImages(from: NSPasteboard.general) { return }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !LCARSMedia.extract(from: sender.draggingPasteboard).isEmpty {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if !LCARSMedia.extract(from: sender.draggingPasteboard).isEmpty {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if insertImages(from: sender.draggingPasteboard) { return true }
        return super.performDragOperation(sender)
    }

    func insertImageMarkdown(_ raw: String) {
        insertMarkdown(raw)
    }

    private func insertImages(from pasteboard: NSPasteboard) -> Bool {
        let sources = LCARSMedia.extract(from: pasteboard)
        guard !sources.isEmpty, let importImages else { return false }
        let lines = importImages(sources)
        guard !lines.isEmpty else { return false }
        insertMarkdown(lines.joined(separator: "\n\n"))
        return true
    }

    private func insertMarkdown(_ raw: String) {
        var block = raw
        let range = selectedRange()
        let ns = string as NSString
        if range.location > 0 {
            let before = ns.substring(with: NSRange(location: range.location - 1, length: 1))
            if before != "\n" {
                block = "\n\n" + block
            } else if range.location >= 2 {
                let two = ns.substring(with: NSRange(location: range.location - 2, length: 2))
                if two != "\n\n" { block = "\n" + block }
            }
        }
        let afterLocation = range.location + range.length
        if afterLocation < ns.length {
            let after = ns.substring(with: NSRange(location: afterLocation, length: 1))
            block += after == "\n" ? "\n" : "\n\n"
        } else {
            block += "\n"
        }
        if shouldChangeText(in: range, replacementString: block) {
            replaceCharacters(in: range, with: block)
            didChangeText()
        }
    }
}

struct LCARSDialogHost: View {
    @ObservedObject var store: LibraryStore
    @Environment(\.lcarsMetrics) private var metrics
    @State private var nameDraft = ""

    var body: some View {
        if let dialog = store.pendingDialog {
            ZStack {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { store.dismissDialog() }

                dialogCard(dialog)
                    .frame(width: (dialog == .importMessages || dialog == .reclaimStorage) ? 640 : 420)
                    .frame(maxHeight: (dialog == .importMessages || dialog == .reclaimStorage) ? 520 : nil)
                    .padding(22)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LCARS.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(LCARSColors.orange, lineWidth: 2)
                    )
                    .onAppear { nameDraft = initialName(for: dialog) }
            }
        }
    }

    @ViewBuilder
    private func dialogCard(_ dialog: LibraryStore.Dialog) -> some View {
        switch dialog {
        case .newNotebook:
            nameDialog(
                title: "AUTHORIZE NEW PAD",
                confirm: "OPEN",
                color: LCARSColors.orange
            ) {
                store.createNotebook(named: nameDraft)
            }
        case .renameNotebook(let id):
            nameDialog(
                title: "REDESIGNATE PAD",
                confirm: "COMMIT",
                color: LCARSColors.amber
            ) {
                store.renameNotebook(id: id, to: nameDraft)
            }
        case .deleteNote:
            confirmDialog(
                title: "PURGE RECORD",
                body: "This record will be removed from the library. The action cannot be reversed.",
                confirm: "PURGE",
                color: LCARS.alertRed
            ) {
                if case .deleteNote(let id) = dialog {
                    store.confirmDeleteNote(id)
                }
            }
        case .deleteNotebook:
            confirmDialog(
                title: "PURGE PAD",
                body: "This pad and every record inside it will be removed from the library.",
                confirm: "PURGE",
                color: LCARS.alertRed
            ) {
                if case .deleteNotebook(let id) = dialog {
                    store.confirmDeleteNotebook(id)
                }
            }
        case .importMessages:
            MessagesImportView(store: store)
        case .reclaimStorage:
            ReclaimStorageView(store: store)
        }
    }

    private func nameDialog(title: String, confirm: String, color: Color, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(color)
            TextField("DESIGNATION", text: $nameDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(LCARSColors.amber)
                .padding(10)
                .background(LCARS.display, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onSubmit(action)
            HStack {
                Spacer()
                Button("ABORT") { store.dismissDialog() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                Button(confirm, action: action)
                    .buttonStyle(LCARSToolbarButtonStyle(color: color))
                    .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func confirmDialog(title: String, body: String, confirm: String, color: Color, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(color)
            Text(body)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(LCARSColors.peach)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("ABORT") { store.dismissDialog() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                Button(confirm, action: action)
                    .buttonStyle(LCARSToolbarButtonStyle(color: color))
            }
        }
    }

    private func initialName(for dialog: LibraryStore.Dialog) -> String {
        if case .renameNotebook(let id) = dialog {
            return store.notebooks.first { $0.id == id }?.name ?? ""
        }
        return ""
    }
}

struct ReclaimStorageView: View {
    @ObservedObject var store: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RECLAIM STORAGE")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(LCARSColors.orange)

            Text(summaryLine)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LCARSColors.amber)

            if store.orphanItems.isEmpty && !store.backupPresent {
                Text("No unreferenced visuals, audio logs, or leftover local backup.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(LCARSColors.peach)
            } else {
                if !store.orphanItems.isEmpty {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(store.orphanItems) { item in
                                Button {
                                    store.toggleOrphan(item.id)
                                } label: {
                                    HStack {
                                        Text(item.kind)
                                            .font(.system(size: 9, weight: .bold, design: .rounded))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 6)
                                            .background(item.kind == "AUDIO" ? LCARSColors.lavender : LCARSColors.cyan, in: Capsule())
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.name)
                                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.black)
                                                .lineLimit(1)
                                            Text("\(item.location)  ·  \(LCARSMedia.formatBytes(item.bytes))")
                                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                                .foregroundStyle(.black.opacity(0.65))
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        store.selectedOrphanIDs.contains(item.id) ? LCARSColors.amber : LCARSColors.peach.opacity(0.55),
                                        in: UnevenRoundedRectangle(
                                            topLeadingRadius: 0,
                                            bottomLeadingRadius: 0,
                                            bottomTrailingRadius: 14,
                                            topTrailingRadius: 14
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(minHeight: 180)
                }

                if store.backupPresent {
                    HStack {
                        Text("LOCAL BACKUP")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(LCARSColors.peach)
                        Text(LCARSMedia.formatBytes(store.backupBytes))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(LCARSColors.amber)
                        Spacer()
                        Button("PURGE BACKUP") { store.purgeLocalBackup() }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
                    }
                    Text("Pre-iCloud copy in Application Support. Live library is already on iCloud Drive.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(LCARS.dim)
                }
            }

            HStack {
                Button("RESCAN") { store.scanOrphans() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                Spacer()
                Button("ABORT") { store.dismissDialog() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach))
                Button("PURGE") { store.purgeSelectedOrphans() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.alertRed))
                    .disabled(store.selectedOrphanIDs.isEmpty)
            }
        }
    }

    private var summaryLine: String {
        let count = store.orphanItems.count
        let bytes = LCARSMedia.formatBytes(store.selectedOrphanBytes)
        if count == 0 { return "SCAN COMPLETE" }
        return "\(count) ORPHAN\(count == 1 ? "" : "S")  ·  \(bytes) SELECTED"
    }
}

struct MessagesImportView: View {
    @ObservedObject var store: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RECEIVE COMMS")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(LCARSColors.orange)

            Text(store.messageImportStatus)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LCARSColors.amber)

            if store.messageImportStatus == "AUTHORIZATION REQUIRED" {
                Text("macOS is holding the Messages archive. Grant Full Disk Access to LCARS Notebook, or authorize chat.db directly.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(LCARSColors.peach)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("SETTINGS") { MessagesArchive.openPrivacySettings() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                    Button("AUTHORIZE") { store.authorizeMessagesDatabase() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                }
            } else {
                TextField("SCAN CHANNEL", text: $store.messageChatQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(LCARSColors.amber)
                    .padding(8)
                    .background(LCARS.display, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(store.filteredMessageChats) { chat in
                            Button {
                                store.toggleMessageChat(chat.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(chat.title)
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .foregroundStyle(.black)
                                            .lineLimit(1)
                                        Text("\(chat.handleLabel)  ·  \(chat.count)  ·  \(NotebookStardate.short(from: chat.lastDate))")
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.black.opacity(0.65))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if chat.isGroup {
                                        Text("GROUP")
                                            .font(.system(size: 9, weight: .bold, design: .rounded))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 6)
                                            .background(LCARSColors.lavender, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    store.selectedMessageChatIDs.contains(chat.id) ? LCARSColors.amber : LCARSColors.peach.opacity(0.55),
                                    in: UnevenRoundedRectangle(
                                        topLeadingRadius: 0,
                                        bottomLeadingRadius: 0,
                                        bottomTrailingRadius: 14,
                                        topTrailingRadius: 14
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(minHeight: 220)
            }

            HStack {
                Spacer()
                Button("ABORT") { store.dismissDialog() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                if store.messageImportStatus != "AUTHORIZATION REQUIRED" {
                    Button("RECEIVE") { store.importSelectedMessages() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                        .disabled(store.selectedMessageChatIDs.isEmpty)
                }
            }
        }
    }
}
