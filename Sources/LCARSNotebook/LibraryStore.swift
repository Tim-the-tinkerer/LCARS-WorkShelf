import LCARSChronometry
import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var document: LibraryDocument
    @Published var filter: LibraryFilter = .all
    @Published var selectedNoteID: UUID?
    @Published var searchText: String = ""
    @Published var editorMode: EditorMode = .view
    @Published var sort: NoteSort = .updated
    @Published var fontSize: Double = 14
    @Published var statusMessage: String = "LIBRARY ONLINE"
    @Published var storageMode: StorageMode = .local
    @Published var pendingDialog: Dialog?
    @Published var tagDraft: String = ""
    @Published var messageChats: [MessageChat] = []
    @Published var messageChatQuery: String = ""
    @Published var selectedMessageChatIDs: Set<Int64> = []
    @Published var messageImportStatus: String = ""
    @Published var orphanItems: [OrphanMedia] = []
    @Published var selectedOrphanIDs: Set<String> = []
    @Published var backupBytes: Int64 = 0
    @Published var backupPresent = false
    private var messagesDatabase: URL?

    private var saveWorkItem: DispatchWorkItem?
    private var filePresenter: LibraryFilePresenter?
    private var lastLocalWrite = Date.distantPast
    private var isDirty = false
    private var pendingUnusedMedia: Set<String> = []
    @Published var stardateMode: StardateMode = stardatePreferences.mode
    @Published var useUTC: Bool = stardatePreferences.useUTC
    @Published var stardateText: String = NotebookStardate.format()
    @Published var earthTimeText: String = NotebookStardate.earthTime()

    enum Dialog: Equatable {
        case newNotebook
        case renameNotebook(UUID)
        case deleteNote(UUID)
        case deleteNotebook(UUID)
        case importMessages
        case reclaimStorage
    }

    private static let defaultsPrefix = "lcars.notebook."

    init() {
        let boot = CloudVault.prepare()
        storageMode = CloudVault.mode
        document = Self.loadDocument()
        restoreSession()
        if document.notebooks.isEmpty, CloudVault.mode != .acquiring {
            document = Self.seedLibrary()
            persistNow()
        }
        if selectedNoteID == nil {
            selectedNoteID = visibleNotes.first?.id
        }
        statusMessage = boot
        startCloudPresenter()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if AudioLogSession.shared.isRecording { self.finishAudioLog() }
                self.flushPendingChanges()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSUbiquityIdentityDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleIdentityChange()
            }
        }
    }

    // MARK: - Derived

    var notebooks: [Notebook] { document.notebooks }

    var selectedNotebook: Notebook? {
        guard case .notebook(let id) = filter else { return nil }
        return notebooks.first { $0.id == id }
    }

    var selectedNote: Note? {
        guard let selectedNoteID else { return nil }
        return document.notes.first { $0.id == selectedNoteID }
    }

    var selectedNoteIndex: Int? {
        guard let selectedNoteID else { return nil }
        return document.notes.firstIndex { $0.id == selectedNoteID }
    }

    var visibleNotes: [Note] {
        var notes = document.notes
        switch filter {
        case .all:
            break
        case .pinned:
            notes = notes.filter(\.pinned)
        case .notebook(let id):
            notes = notes.filter { $0.notebookID == id }
        }
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notes = notes.filter { $0.matches(searchText) }
        }
        notes.sort { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            switch sort {
            case .updated:
                return lhs.updatedAt > rhs.updatedAt
            case .created:
                return lhs.createdAt > rhs.createdAt
            case .title:
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
        }
        return notes
    }

    var totalNoteCount: Int { document.notes.count }

    var pinnedCount: Int { document.notes.filter(\.pinned).count }

    func noteCount(in notebookID: UUID) -> Int {
        document.notes.filter { $0.notebookID == notebookID }.count
    }

    func notebook(for note: Note) -> Notebook? {
        document.notebooks.first { $0.id == note.notebookID }
    }

    // MARK: - Notes

    @discardableResult
    func createNote() -> Note {
        let notebookID = destinationNotebookID()
        let note = Note(
            notebookID: notebookID,
            title: "",
            body: "",
            tags: []
        )
        document.notes.insert(note, at: 0)
        selectedNoteID = note.id
        if case .pinned = filter {
            filter = .notebook(notebookID)
        }
        setEditorMode(.compose)
        flash("NEW RECORD OPENED")
        persistSoon()
        return note
    }

    var isComposing: Bool { editorMode == .compose }

    func beginComposing() {
        setEditorMode(.compose)
        flash("COMPOSE")
    }

    func beginViewing() {
        setEditorMode(.view)
        flash("VIEW LOCK")
    }

    func updateSelectedTitle(_ title: String) {
        guard isComposing else { return }
        guard let index = selectedNoteIndex else { return }
        if document.notes[index].title == title { return }
        document.notes[index].title = title
        document.notes[index].updatedAt = Date()
        persistSoon()
    }

    func updateSelectedBody(_ body: String) {
        guard isComposing else { return }
        applyBody(body)
    }

    private func applyBody(_ body: String) {
        guard let index = selectedNoteIndex else { return }
        let previous = document.notes[index].body
        if previous == body { return }
        let oldRefs = Set(LCARSMedia.localFilenames(in: previous))
        let newRefs = Set(LCARSMedia.localFilenames(in: body))
        pendingUnusedMedia.subtract(newRefs.subtracting(oldRefs))
        pendingUnusedMedia.formUnion(oldRefs.subtracting(newRefs))
        document.notes[index].body = body
        document.notes[index].updatedAt = Date()
        persistSoon()
    }

    func addTag(_ raw: String) {
        guard isComposing else { return }
        let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()
        guard !tag.isEmpty, let index = selectedNoteIndex else { return }
        if !document.notes[index].tags.contains(tag) {
            document.notes[index].tags.append(tag)
            document.notes[index].updatedAt = Date()
            persistSoon()
        }
        tagDraft = ""
    }

    func removeTag(_ tag: String) {
        guard isComposing else { return }
        guard let index = selectedNoteIndex else { return }
        document.notes[index].tags.removeAll { $0 == tag }
        document.notes[index].updatedAt = Date()
        persistSoon()
    }

    func togglePin(id: UUID? = nil) {
        let target = id ?? selectedNoteID
        guard let target, let index = document.notes.firstIndex(where: { $0.id == target }) else { return }
        document.notes[index].pinned.toggle()
        document.notes[index].updatedAt = Date()
        flash(document.notes[index].pinned ? "RECORD PINNED" : "PIN RELEASED")
        persistSoon()
    }

    func duplicateSelected() {
        guard let note = selectedNote else { return }
        var copy = note
        copy.id = UUID()
        copy.title = note.title.isEmpty ? note.displayTitle : "\(note.title) COPY"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.pinned = false
        document.notes.insert(copy, at: 0)
        selectedNoteID = copy.id
        flash("RECORD REPLICATED")
        persistSoon()
    }

    func requestDeleteSelected() {
        guard let id = selectedNoteID else { return }
        pendingDialog = .deleteNote(id)
    }

    func confirmDeleteNote(_ id: UUID) {
        let nextID = neighborNoteID(around: id)
        document.notes.removeAll { $0.id == id }
        selectedNoteID = nextID ?? visibleNotes.first?.id
        pendingDialog = nil
        LCARSMedia.purgeOrphans(referencedBy: document.notes.map(\.body))
        flash("RECORD PURGED")
        persistSoon()
    }

    func selectNote(id: UUID) {
        if selectedNoteID != id {
            editorMode = .view
        }
        selectedNoteID = id
        persistSession()
    }

    func selectNeighbor(offset: Int) {
        let notes = visibleNotes
        guard !notes.isEmpty else { return }
        let current = notes.firstIndex(where: { $0.id == selectedNoteID }) ?? -1
        let next = min(max(current + offset, 0), notes.count - 1)
        selectNote(id: notes[next].id)
    }

    func moveSelected(to notebookID: UUID) {
        guard let index = selectedNoteIndex else { return }
        document.notes[index].notebookID = notebookID
        document.notes[index].updatedAt = Date()
        flash("RECORD TRANSFERRED")
        persistSoon()
    }

    // MARK: - Notebooks

    func beginNewNotebook() {
        pendingDialog = .newNotebook
    }

    func createNotebook(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            pendingDialog = nil
            return
        }
        let used = Set(document.notebooks.map(\.colorIndex))
        let colorIndex = (0..<LCARS.notebookColors.count).first { !used.contains($0) } ?? document.notebooks.count
        let notebook = Notebook(name: name, colorIndex: colorIndex)
        document.notebooks.append(notebook)
        filter = .notebook(notebook.id)
        pendingDialog = nil
        flash("PAD \(notebook.displayName) ONLINE")
        persistSoon()
    }

    func beginRenameSelectedNotebook() {
        guard let notebook = selectedNotebook else { return }
        pendingDialog = .renameNotebook(notebook.id)
    }

    func renameNotebook(id: UUID, to raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = document.notebooks.firstIndex(where: { $0.id == id }) else { return }
        if !name.isEmpty {
            document.notebooks[index].name = name
            flash("PAD RENAMED")
            persistSoon()
        }
        pendingDialog = nil
    }

    func requestDeleteSelectedNotebook() {
        guard case .notebook(let id) = filter, document.notebooks.count > 1 else {
            flash("PRIMARY PAD CANNOT BE PURGED")
            return
        }
        pendingDialog = .deleteNotebook(id)
    }

    func confirmDeleteNotebook(_ id: UUID) {
        guard document.notebooks.count > 1 else {
            pendingDialog = nil
            return
        }
        document.notes.removeAll { $0.notebookID == id }
        document.notebooks.removeAll { $0.id == id }
        filter = .all
        selectedNoteID = visibleNotes.first?.id
        pendingDialog = nil
        LCARSMedia.purgeOrphans(referencedBy: document.notes.map(\.body))
        flash("PAD PURGED")
        persistSoon()
    }

    func setFilter(_ next: LibraryFilter) {
        filter = next
        if let first = visibleNotes.first, selectedNote.map({ !$0.matches(searchText) || !isVisible($0) }) ?? true {
            selectNote(id: first.id)
        }
        persistSession()
    }

    func setEditorMode(_ mode: EditorMode) {
        editorMode = mode
        persistSession()
    }

    func setSort(_ next: NoteSort) {
        sort = next
        persistSession()
    }

    func adjustFont(_ delta: Double) {
        fontSize = min(max(fontSize + delta, 11), 22)
        persistSession()
    }

    func dismissDialog() {
        pendingDialog = nil
    }

    // MARK: - Import / export

    func toggleChecklist(at index: Int) {
        guard let current = selectedNote else { return }
        applyBody(Markdown.toggleChecklist(in: current.body, at: index))
    }

    func insertTable() {
        insertMarkdownBlock("""
        | Header | Header |
        | --- | --- |
        |  |  |
        """)
        flash("TABLE INSERTED")
    }

    func insertChecklist() {
        insertMarkdownBlock("- [ ] ")
        flash("TASK INSERTED")
    }

    func toggleAudioLog() {
        if AudioLogSession.shared.isRecording {
            finishAudioLog()
            return
        }
        if selectedNote == nil {
            createNote()
        }
        setEditorMode(.compose)
        AudioLogSession.shared.startRecording()
        flash("AUDIO LOG RECORDING")
    }

    func finishAudioLog() {
        guard let url = AudioLogSession.shared.stopRecording() else {
            flash(AudioLogSession.shared.lastError ?? "LOG EMPTY")
            return
        }
        do {
            let caption = "Audio log \(NotebookStardate.short(from: Date()))"
            let visual = try LCARSAudio.importFile(at: url, alt: caption)
            try? FileManager.default.removeItem(at: url)
            insertMarkdownBlock(LCARSAudio.markdown(for: visual))
            flash("AUDIO LOG STORED")
        } catch {
            flash("LOG STORE FAULT")
        }
    }

    func attachAudioFromPanel() {
        if selectedNote == nil { createNote() }
        setEditorMode(.compose)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.title = "Receive Audio Log"
        panel.prompt = "Receive"
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in
                self?.importAudioFiles(panel.urls)
            }
        }
    }

    private func importAudioFiles(_ urls: [URL]) {
        var lines: [String] = []
        for url in urls {
            if let visual = try? LCARSAudio.importFile(at: url) {
                lines.append(LCARSAudio.markdown(for: visual))
            }
        }
        guard !lines.isEmpty else {
            flash("AUDIO RECEIVE FAILED")
            return
        }
        insertMarkdownBlock(lines.joined(separator: "\n\n"))
        flash(lines.count == 1 ? "AUDIO LOG RECEIVED" : "\(lines.count) AUDIO LOGS RECEIVED")
    }

    func attachImagesFromPanel() {
        guard selectedNote != nil else {
            flash("NO RECORD SELECTED")
            return
        }
        setEditorMode(.compose)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.title = "Attach Visual"
        panel.prompt = "Attach"
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in
                self?.importAndInsert(sources: panel.urls.map { .url($0) })
            }
        }
    }

    @discardableResult
    func markdownForImportedSources(_ sources: [ImageImportSource]) -> [String] {
        var lines: [String] = []
        for source in sources {
            do {
                let visual = try LCARSMedia.importSource(source)
                lines.append("![\(visual.alt)](\(visual.reference))")
            } catch {
                continue
            }
        }
        return lines
    }

    func importAndInsert(sources: [ImageImportSource]) {
        let lines = markdownForImportedSources(sources)
        guard !lines.isEmpty else {
            flash("VISUAL FAULT")
            return
        }
        insertMarkdownBlock(lines.joined(separator: "\n\n"))
        flash(lines.count == 1 ? "VISUAL ATTACHED" : "\(lines.count) VISUALS ATTACHED")
    }

    func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard isComposing else { return false }
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
                    let url: URL? = {
                        if let url = item as? URL { return url }
                        if let data = item as? Data {
                            return URL(dataRepresentation: data, relativeTo: nil)
                        }
                        return nil
                    }()
                    guard let url else { return }
                    Task { @MainActor in
                        self?.importAndInsert(sources: [.url(url)])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        self?.importAndInsert(sources: [.data(data, type: nil, name: "Dropped visual")])
                    }
                }
            }
        }
        return accepted
    }

    func insertMarkdownBlock(_ raw: String) {
        setEditorMode(.compose)
        let request = LCARSInsertTextRequest(text: raw)
        NotificationCenter.default.post(name: .lcarsNotebookInsertText, object: request)
        if request.accepted { return }
        appendToSelectedBody(raw)
    }

    private func appendToSelectedBody(_ raw: String) {
        guard let index = selectedNoteIndex else { return }
        var body = document.notes[index].body
        if !body.isEmpty, !body.hasSuffix("\n\n") {
            body += body.hasSuffix("\n") ? "\n" : "\n\n"
        }
        body += raw
        if !body.hasSuffix("\n") { body += "\n" }
        document.notes[index].body = body
        document.notes[index].updatedAt = Date()
        persistSoon()
    }

    func exportSelected() {
        guard let note = selectedNote else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = sanitizeFilename(note.displayTitle) + ".md"
        panel.title = "Transmit Record"
        panel.prompt = "Transmit"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            let markdown = Self.markdownFile(for: note)
            do {
                try markdown.write(to: url, atomically: true, encoding: .utf8)
                try LCARSMedia.copyLocalMedia(from: note.body, to: url.deletingLastPathComponent())
                Task { @MainActor in
                    let visuals = LCARSMedia.localFilenames(in: note.body).count
                    self?.flash(visuals > 0 ? "RECORD AND VISUALS TRANSMITTED" : "RECORD TRANSMITTED")
                }
            } catch {
                Task { @MainActor in self?.flash("TRANSMIT FAILED") }
            }
        }
    }

    func exportSelectedHTML() {
        guard let note = selectedNote else {
            flash("NO RECORD SELECTED")
            return
        }
        presentHTMLExport(
            filename: sanitizeFilename(note.displayTitle) + ".html",
            title: "Transmit HTML",
            html: HTMLExport.record(note, notebook: notebook(for: note))
        )
    }

    func exportVisibleHTML() {
        let notes = visibleNotes
        guard !notes.isEmpty else {
            flash("NO RECORDS TO TRANSMIT")
            return
        }
        let heading: String
        switch filter {
        case .all: heading = "All Pads"
        case .pinned: heading = "Pinned Records"
        case .notebook: heading = selectedNotebook?.displayName ?? "Pad"
        }
        let payload = notes.map { ($0, notebook(for: $0)) }
        presentHTMLExport(
            filename: sanitizeFilename(heading) + ".html",
            title: "Transmit Visible as HTML",
            html: HTMLExport.dossier(title: heading, notes: payload)
        )
    }

    private func presentHTMLExport(filename: String, title: String, html: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = filename
        panel.title = title
        panel.prompt = "Transmit"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
                Task { @MainActor in
                    self?.flash("HTML TRANSMITTED")
                    NSWorkspace.shared.open(url)
                }
            } catch {
                Task { @MainActor in self?.flash("HTML TRANSMIT FAILED") }
            }
        }
    }

    func beginReclaimStorage() {
        pendingDialog = .reclaimStorage
        scanOrphans()
    }

    func scanOrphans() {
        persistNow()
        orphanItems = LCARSMedia.orphanMedia(referencedBy: document.notes.map(\.body))
        selectedOrphanIDs = Set(orphanItems.map(\.id))
        backupPresent = LCARSMedia.localBackupPresent()
        backupBytes = backupPresent ? LCARSMedia.localBackupBytes() : 0
        if orphanItems.isEmpty && !backupPresent {
            flash("NO ORPHANED STORAGE")
        }
    }

    var selectedOrphanBytes: Int64 {
        orphanItems.filter { selectedOrphanIDs.contains($0.id) }.reduce(0) { $0 + $1.bytes }
    }

    func toggleOrphan(_ id: String) {
        if selectedOrphanIDs.contains(id) {
            selectedOrphanIDs.remove(id)
        } else {
            selectedOrphanIDs.insert(id)
        }
    }

    func purgeSelectedOrphans() {
        let doomed = orphanItems.filter { selectedOrphanIDs.contains($0.id) }
        if let playing = AudioLogSession.shared.playingSource,
           let name = LCARSMedia.safeFilename(for: playing),
           doomed.contains(where: { $0.name == name }) {
            AudioLogSession.shared.stopPlayback()
        }
        LCARSMedia.removeURLs(doomed.map(\.url))
        let count = doomed.count
        scanOrphans()
        flash(count == 0 ? "NO MEDIA SELECTED" : (count == 1 ? "ORPHAN PURGED" : "\(count) ORPHANS PURGED"))
        if orphanItems.isEmpty && !backupPresent {
            pendingDialog = nil
        }
    }

    func purgeLocalBackup() {
        guard backupPresent else { return }
        LCARSMedia.purgeLocalBackup()
        scanOrphans()
        flash("LOCAL BACKUP PURGED")
        if orphanItems.isEmpty && !backupPresent {
            pendingDialog = nil
        }
    }

    func beginImportMessages() {
        pendingDialog = .importMessages
        messageChatQuery = ""
        selectedMessageChatIDs = []
        messageImportStatus = "ACQUIRING COMMS…"
        messageChats = []
        messagesDatabase = MessagesArchive.canReadDefault() ? MessagesArchive.defaultDatabase : nil
        reloadMessageChats()
    }

    func authorizeMessagesDatabase() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "Authorize Messages Archive"
        panel.message = "Select chat.db or the Messages folder in Home → Library → Messages."
        panel.prompt = "Authorize"
        panel.directoryURL = MessagesArchive.defaultFolder
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.setMessagesDatabase(from: url)
            }
        }
    }

    func toggleMessageChat(_ id: Int64) {
        if selectedMessageChatIDs.contains(id) {
            selectedMessageChatIDs.remove(id)
        } else {
            selectedMessageChatIDs.insert(id)
        }
    }

    var filteredMessageChats: [MessageChat] {
        let q = messageChatQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return messageChats }
        return messageChats.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.handleLabel.localizedCaseInsensitiveContains(q)
        }
    }

    func importSelectedMessages() {
        let ids = selectedMessageChatIDs
        guard !ids.isEmpty else {
            messageImportStatus = "NO CHANNEL SELECTED"
            return
        }
        let notebookID = destinationNotebookID()
        var imported = 0
        for chat in messageChats where ids.contains(chat.id) {
            do {
                let lines = try MessagesArchive.loadTranscript(chatID: chat.id, from: messagesDatabase)
                var body = MessagesArchive.renderMarkdown(chat: chat, lines: lines)
                body = LCARSMedia.ingestReferencedImages(
                    in: body,
                    relativeTo: MessagesArchive.defaultFolder
                )
                let note = Note(
                    notebookID: notebookID,
                    title: chat.title,
                    body: body,
                    tags: ["MESSAGES", "COMMS"]
                )
                document.notes.insert(note, at: 0)
                selectedNoteID = note.id
                imported += 1
            } catch {
                continue
            }
        }
        if imported == 0 {
            messageImportStatus = "RECEIVE FAILED"
            flash("COMMS RECEIVE FAILED")
            return
        }
        pendingDialog = nil
        flash(imported == 1 ? "CHANNEL RECEIVED" : "\(imported) CHANNELS RECEIVED")
        persistSoon()
    }

    private func setMessagesDatabase(from url: URL) {
        var db = url
        if url.hasDirectoryPath {
            db = url.appendingPathComponent("chat.db")
        }
        if db.lastPathComponent != "chat.db" {
            messageImportStatus = "SELECT CHAT.DB"
            return
        }
        messagesDatabase = db
        reloadMessageChats()
    }

    private func reloadMessageChats() {
        do {
            messageChats = try MessagesArchive.loadChats(from: messagesDatabase)
            messageImportStatus = messageChats.isEmpty ? "NO CHANNELS" : "\(messageChats.count) CHANNELS"
        } catch MessagesArchiveError.unauthorized {
            messageChats = []
            messageImportStatus = "AUTHORIZATION REQUIRED"
        } catch {
            messageChats = []
            messageImportStatus = "COMMS FAULT"
        }
    }

    func importMarkdown() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.title = "Receive Records"
        panel.prompt = "Receive"
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in
                self?.ingest(urls: panel.urls)
            }
        }
    }

    private func ingest(urls: [URL]) {
        let notebookID = destinationNotebookID()
        var imported: Note?
        for url in urls {
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let parsed = Self.parseImportedMarkdown(raw, fallbackTitle: url.deletingPathExtension().lastPathComponent)
            let body = LCARSMedia.ingestReferencedImages(
                in: parsed.body,
                relativeTo: url.deletingLastPathComponent()
            )
            let note = Note(notebookID: notebookID, title: parsed.title, body: body, tags: parsed.tags)
            document.notes.insert(note, at: 0)
            imported = note
        }
        if let imported {
            selectedNoteID = imported.id
            flash(urls.count == 1 ? "RECORD RECEIVED" : "\(urls.count) RECORDS RECEIVED")
            persistSoon()
        } else {
            flash("RECEIVE FAILED")
        }
    }

    // MARK: - Persistence

    func persistSoon() {
        isDirty = true
        statusMessage = CloudVault.usingICloud ? "BUFFERING TO ICLOUD…" : "BUFFERING…"
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistNow()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    @discardableResult
    private func reclaimUnusedMedia() -> Int {
        guard !pendingUnusedMedia.isEmpty else { return 0 }
        let used = Set(document.notes.flatMap { LCARSMedia.localFilenames(in: $0.body) })
        let doomed = pendingUnusedMedia.subtracting(used)
        pendingUnusedMedia.removeAll()
        if let playing = AudioLogSession.shared.playingSource,
           let name = LCARSMedia.safeFilename(for: playing),
           doomed.contains(name) {
            AudioLogSession.shared.stopPlayback()
        }
        LCARSMedia.removeFiles(named: doomed)
        return doomed.count
    }

    func flushPendingChanges() {
        if isDirty { persistNow() }
    }

    func persistNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(document)
            lastLocalWrite = Date()
            try CloudVault.writeDocument(data)
            isDirty = false
            persistSession()
            storageMode = CloudVault.mode
            let reclaimed = reclaimUnusedMedia()
            if reclaimed > 0 {
                statusMessage = reclaimed == 1 ? "MEDIA PURGED FROM STORAGE" : "\(reclaimed) MEDIA PURGED FROM STORAGE"
            } else {
                statusMessage = CloudVault.usingICloud ? "RECORD STORED · ICLOUD" : "RECORD STORED · LOCAL"
            }
        } catch {
            statusMessage = CloudVault.usingICloud ? "ICLOUD STORAGE FAULT" : "STORAGE FAULT"
        }
    }

    func revealLibrary() {
        CloudVault.revealInFinder()
        flash(CloudVault.usingICloud ? "ICLOUD FOLDER OPEN" : "LOCAL FOLDER OPEN")
    }

    func setStardateMode(_ mode: StardateMode) {
        guard stardateMode != mode else { return }
        stardateMode = mode
        stardatePreferences.mode = mode
        refreshChronometer()
        flash(mode == .tng ? "STARDATE TNG" : "STARDATE MODERN")
    }

    func cycleStardateMode() {
        setStardateMode(stardateMode == .tng ? .modern : .tng)
    }

    func setUseUTC(_ utc: Bool) {
        guard useUTC != utc else { return }
        useUTC = utc
        stardatePreferences.useUTC = utc
        refreshChronometer()
        flash(utc ? "CHRONOMETER UTC" : "CHRONOMETER LOCAL")
    }

    func toggleUTC() {
        setUseUTC(!useUTC)
    }

    func refreshChronometer(at now: Date = Date()) {
        stardateText = Stardate.format(mode: stardateMode, from: now, useUTC: useUTC)
        earthTimeText = Stardate.earthTime(from: now, useUTC: useUTC)
    }

    func flash(_ message: String) {
        statusMessage = message
    }

    // MARK: - Private

    private func destinationNotebookID() -> UUID {
        if let id = filter.notebookID { return id }
        if let selected = selectedNote { return selected.notebookID }
        return document.notebooks[0].id
    }

    private func isVisible(_ note: Note) -> Bool {
        switch filter {
        case .all: return true
        case .pinned: return note.pinned
        case .notebook(let id): return note.notebookID == id
        }
    }

    private func neighborNoteID(around id: UUID) -> UUID? {
        let notes = visibleNotes
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        if index + 1 < notes.count { return notes[index + 1].id }
        if index > 0 { return notes[index - 1].id }
        return nil
    }

    private func persistSession() {
        let defaults = StationPreferences.defaults
        defaults.set(searchText, forKey: Self.defaultsPrefix + "search")
        defaults.set(editorMode.rawValue, forKey: Self.defaultsPrefix + "mode")
        defaults.set(sort.rawValue, forKey: Self.defaultsPrefix + "sort")
        defaults.set(fontSize, forKey: Self.defaultsPrefix + "font")
        defaults.set(selectedNoteID?.uuidString, forKey: Self.defaultsPrefix + "note")
        switch filter {
        case .all:
            defaults.set("all", forKey: Self.defaultsPrefix + "filter")
        case .pinned:
            defaults.set("pinned", forKey: Self.defaultsPrefix + "filter")
        case .notebook(let id):
            defaults.set("notebook:" + id.uuidString, forKey: Self.defaultsPrefix + "filter")
        }
    }

    private func restoreSession() {
        let defaults = StationPreferences.defaults
        if let raw = defaults.string(forKey: Self.defaultsPrefix + "mode") {
            editorMode = EditorMode(rawValue: raw) ?? .view
        }
        if let raw = defaults.string(forKey: Self.defaultsPrefix + "sort"),
           let next = NoteSort(rawValue: raw) {
            sort = next
        }
        let storedFont = defaults.double(forKey: Self.defaultsPrefix + "font")
        if storedFont >= 11 { fontSize = storedFont }
        if let raw = defaults.string(forKey: Self.defaultsPrefix + "note"),
           let id = UUID(uuidString: raw),
           document.notes.contains(where: { $0.id == id }) {
            selectedNoteID = id
        }
        if let raw = defaults.string(forKey: Self.defaultsPrefix + "filter") {
            if raw == "pinned" {
                filter = .pinned
            } else if raw.hasPrefix("notebook:"),
                      let id = UUID(uuidString: String(raw.dropFirst("notebook:".count))),
                      document.notebooks.contains(where: { $0.id == id }) {
                filter = .notebook(id)
            } else {
                filter = .all
            }
        }
    }

    private func startCloudPresenter() {
        filePresenter = LibraryFilePresenter(url: CloudVault.documentURL) { [weak self] in
            Task { @MainActor in
                self?.handleRemoteChange()
            }
        }
    }

    private func handleRemoteChange() {
        if Date().timeIntervalSince(lastLocalWrite) < 1.2 { return }
        if isDirty { return }
        let incoming = Self.loadDocument()
        if incoming.notebooks.isEmpty, incoming.notes.isEmpty {
            if CloudVault.mode == .acquiring { return }
            return
        }
        CloudVault.markDownloadSettled()
        storageMode = CloudVault.mode
        if incoming != document {
            document = incoming
            if let selectedNoteID, !incoming.notes.contains(where: { $0.id == selectedNoteID }) {
                self.selectedNoteID = visibleNotes.first?.id
            }
            flash("LIBRARY UPDATED FROM ICLOUD")
        } else if statusMessage.contains("ACQUIRING") {
            flash("ICLOUD DRIVE ONLINE")
        }
    }

    private func handleIdentityChange() {
        persistNow()
        let boot = CloudVault.prepare()
        storageMode = CloudVault.mode
        filePresenter = nil
        startCloudPresenter()
        let incoming = Self.loadDocument()
        if !incoming.notebooks.isEmpty {
            document = incoming
        } else if CloudVault.mode != .acquiring {
            persistNow()
        }
        flash(boot)
    }

    private static func loadDocument() -> LibraryDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = CloudVault.readDocument(),
              let decoded = try? decoder.decode(LibraryDocument.self, from: data),
              !decoded.notebooks.isEmpty else {
            return .empty
        }
        CloudVault.markDownloadSettled()
        return decoded
    }

    private static func markdownFile(for note: Note) -> String {
        var lines: [String] = []
        lines.append("---")
        lines.append("title: \(note.displayTitle)")
        if !note.tags.isEmpty {
            lines.append("tags: \(note.tags.joined(separator: ", "))")
        }
        lines.append("stardate: \(NotebookStardate.short(from: note.updatedAt))")
        lines.append("---")
        lines.append("")
        if note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("# \(note.displayTitle)")
        } else {
            lines.append(note.body)
        }
        if !lines.last!.hasSuffix("\n") {
            return lines.joined(separator: "\n") + "\n"
        }
        return lines.joined(separator: "\n")
    }

    private static func parseImportedMarkdown(_ raw: String, fallbackTitle: String) -> (title: String, body: String, tags: [String]) {
        var title = fallbackTitle
        var tags: [String] = []
        var body = raw
        if raw.hasPrefix("---") {
            let parts = raw.split(separator: "\n", omittingEmptySubsequences: false)
            if let end = parts.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
                let front = parts[1..<end]
                for line in front {
                    let text = String(line)
                    if text.lowercased().hasPrefix("title:") {
                        title = text.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    } else if text.lowercased().hasPrefix("tags:") {
                        tags = text.dropFirst(5)
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                            .filter { !$0.isEmpty }
                    }
                }
                body = parts[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines)
            }
        }
        if title == fallbackTitle, let first = body.split(whereSeparator: \.isNewline).first {
            let line = first.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
            if !line.isEmpty { title = String(line) }
        }
        return (title, body, tags)
    }

    private func sanitizeFilename(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
        return String(cleaned.prefix(48))
    }

    private static func seedLibrary() -> LibraryDocument {
        let personal = Notebook(name: "Personal Log", colorIndex: 0)
        let mission = Notebook(name: "Mission Briefs", colorIndex: 7)
        let science = Notebook(name: "Science", colorIndex: 6)
        let archive = Notebook(name: "Archive", colorIndex: 2)

        let welcome = Note(
            notebookID: personal.id,
            title: "Library Access",
            body: """
            # LIBRARY ACCESS

            Welcome to **LCARS Notebook**. This station keeps personal logs, mission briefs, and science notes in **iCloud Drive** so every record and visual follows you across Macs signed into the same account.

            ## Pads

            The left rail lists every **PAD** (notebook). `ALL` shows the full library. `PINNED` holds records you have locked to the top of the index.

            ## Commands

            - **NEW LOG** — open a fresh record
            - **NEW PAD** — create a notebook
            - **TABLE** / **TASK** — insert a markdown table or checklist item (Compose)
            - **COMPOSE / VIEW** — edit or lock the record. Records open locked. Click a visual in View to expand it.
            - **PIN** — keep a record at the head of the index
            - **IMAGE** — attach a visual, or paste / drop one into compose
            - **LOG** — record an audio log into the current record (`⌘R` to start and stop)
            - **TRANSMIT** — export markdown
            - **HTML** — export an interactive LCARS page (`⇧⌘E`); right-click for the whole index
            - **RECEIVE** — import a markdown file
            - **COMMS** — import Messages conversations from this Mac
            - **REVEAL** — open the iCloud library folder
            - **RECLAIM** — find and purge media that is no longer in any record

            Markdown is accepted: headings, lists, checklists (`- [ ]`), tables, emphasis, `inline code`, fenced blocks, quotes, and visuals:

            `![caption](media/file.png)` or a network URL.

            Listed amounts (`Pennies 1.79`) and math (`2 + 2`, `3 x 4`) total automatically in the header and preview.

            Click a visual in View or in the HTML station to expand it. Checkboxes still toggle in View.

            > Computer. Begin recording.
            """,
            tags: ["LCARS", "HOWTO"],
            pinned: true
        )

        let brief = Note(
            notebookID: mission.id,
            title: "Survey of Sector 441",
            body: """
            # SURVEY OF SECTOR 441

            **Objective.** Chart the Class-M world on the far side of the nebula and log any pre-warp civilizations.

            ## Away Team

            1. Command
            2. Science
            3. Medical
            4. Security

            ## Constraints

            - Prime Directive remains in force
            - No transporter lock through the ion storm
            - Shuttle *Armstrong* is standing by in shuttlebay 2

            ```
            ORBIT:     312 km
            PERIOD:    19.4 h
            ATMOS:     N2 / O2
            ```

            Return window: stardate of departure + 2.4.
            """,
            tags: ["MISSION", "SURVEY"]
        )

        let lab = Note(
            notebookID: science.id,
            title: "Dilithium Fracture Notes",
            body: """
            # DILITHIUM FRACTURE NOTES

            Recrystallization of the cracked matrix is holding at 94% under a low-frequency warp field.

            ## Observations

            - Hairline fractures follow the *theta* plane
            - Magnetic confinement above 2.1 tesla stalls the heal
            - A brief theta-band pulse reseals the surface

            Next: try the same pulse on the backup pair in locker 7.
            """,
            tags: ["SCIENCE", "WARP"]
        )

        return LibraryDocument(
            notebooks: [personal, mission, science, archive],
            notes: [welcome, brief, lab],
            schemaVersion: LibraryDocument.currentSchema
        )
    }
}
