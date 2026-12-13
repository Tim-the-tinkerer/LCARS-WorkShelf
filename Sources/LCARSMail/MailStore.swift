import LCARSChronometry
import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class MailStore: ObservableObject {
    @Published var accounts: [MailAccount] = []
    @Published var selectedAccountID: UUID?
    @Published var folders: [MailFolder] = []
    @Published var selectedFolderPath: String?
    @Published var headers: [MailHeader] = []
    @Published var selectedMessageID: String?
    @Published var body: MailBody?
    @Published var searchText = ""
    @Published var statusMessage = "SUBSPACE BUFFER READY"
    @Published var linkState: LinkState = .demo
    @Published var isBusy = false
    @Published var readerMode: ReaderMode = .plain
    @Published var allowRemoteVisuals = false
    @Published var stardateMode: StardateMode
    @Published var useUTC: Bool
    @Published var now = Date()
    @Published var dialog: MailDialog = .none
    @Published var compose: ComposeDraft?
    @Published var flashCopied = false
    @Published var bodyError: String?
    @Published var pane: StationPane = .mail
    let roster = ContactStore()

    private let imap = IMAPClient()
    private var connectedAccountID: UUID?
    private var demoBodies: [String: [UInt32: MailBody]] = [:]
    private var nextDemoUID: UInt32 = 2000
    private var syncGeneration = 0
    private var folderSyncGeneration = 0
    private var bodyLoadTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init() {
        stardateMode = stardatePreferences.mode
        useUTC = stardatePreferences.useUTC
        if let raw = StationPreferences.defaults.string(forKey: "lcars.mail.pane"),
           let saved = StationPane(rawValue: raw) {
            pane = saved
        }
        roster.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        loadAccounts()
        Task { await bootstrap() }
    }

    deinit {
        bodyLoadTask?.cancel()
    }

    var selectedAccount: MailAccount? {
        accounts.first { $0.id == selectedAccountID }
    }

    var selectedFolder: MailFolder? {
        folders.first { $0.path == selectedFolderPath }
    }

    var selectedHeader: MailHeader? {
        visibleHeaders.first { $0.id == selectedMessageID } ?? headers.first { $0.id == selectedMessageID }
    }

    var visibleHeaders: [MailHeader] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [MailHeader]
        if query.isEmpty {
            filtered = headers
        } else {
            filtered = headers.filter { header in
                header.subject.lowercased().contains(query)
                    || header.fromLine.lowercased().contains(query)
                    || header.snippet.lowercased().contains(query)
                    || header.to.map(\.display).joined().lowercased().contains(query)
            }
        }
        return filtered.sorted { $0.date > $1.date }
    }

    var unreadCount: Int { headers.filter { !$0.flags.seen }.count }
    var flaggedCount: Int { headers.filter { $0.flags.flagged }.count }
    var trashFolder: MailFolder? { folders.first { $0.role == .trash } }
    var spamFolder: MailFolder? { folders.first { $0.role == .junk } }

    var filingDestinations: [MailFolder] {
        folders
            .filter { isUserFilingDestination($0) && $0.path != selectedFolderPath }
            .sorted { $0.filingLabel.localizedCaseInsensitiveCompare($1.filingLabel) == .orderedAscending }
    }
    var currentFolderIsDisposable: Bool {
        selectedFolder?.role == .trash || selectedFolder?.role == .junk
    }

    var stardateText: String {
        Stardate.format(mode: stardateMode, from: now, useUTC: useUTC)
    }

    var earthTimeText: String {
        Stardate.earthTime(from: now, useUTC: useUTC)
    }

    var headerPath: String {
        if pane == .roster {
            if let contact = roster.selected {
                return "ROSTER  /  \(contact.displayName.uppercased())"
            }
            return "ROSTER"
        }
        let station = selectedAccount?.shortLabel ?? "NO STATION"
        let folder = selectedFolder?.railLabel ?? "—"
        if let header = selectedHeader {
            return "\(station)  /  \(folder)  /  \(header.subjectLine.uppercased())"
        }
        return "\(station)  /  \(folder)"
    }

    // MARK: - Lifecycle

    private func loadAccounts() {
        var stored = MailCache.loadAccounts()
        if !stored.contains(where: \.isDemo) {
            stored.insert(.demo(), at: 0)
        }
        accounts = stored
        MailCache.saveAccounts(accounts)
        if let saved = StationPreferences.defaults.string(forKey: "lcars.mail.selectedAccount"),
           let id = UUID(uuidString: saved),
           accounts.contains(where: { $0.id == id }) {
            selectedAccountID = id
        } else {
            selectedAccountID = accounts.first?.id
        }
    }

    private func persistAccounts() {
        MailCache.saveAccounts(accounts.filter { !$0.isDemo } + accounts.filter(\.isDemo))
        if let selectedAccountID {
            StationPreferences.defaults.set(selectedAccountID.uuidString, forKey: "lcars.mail.selectedAccount")
        }
    }

    private func bootstrap() async {
        let liveIDs = accounts.filter { !$0.isDemo }.map(\.id)
        await KeychainStore.upgradeAll(accountIDs: liveIDs)
        guard let account = selectedAccount else { return }
        await selectAccount(account)
    }

    func selectAccount(_ account: MailAccount) async {
        selectedAccountID = account.id
        persistAccounts()
        selectedFolderPath = nil
        headers = []
        selectedMessageID = nil
        body = nil
        searchText = ""
        if account.isDemo {
            await imap.disconnect()
            connectedAccountID = nil
            loadDemo(account)
            return
        }
        await connectAndSync(account)
    }

    private func connectWithSecret(_ account: MailAccount, password: String) async {
        selectedAccountID = account.id
        persistAccounts()
        selectedFolderPath = nil
        headers = []
        selectedMessageID = nil
        body = nil
        searchText = ""
        await connectAndSync(account, password: password)
    }

    func selectFolder(_ folder: MailFolder) async {
        selectedFolderPath = folder.path
        selectedMessageID = nil
        body = nil
        if selectedAccount?.isDemo == true {
            refreshDemoFolder()
            flash("SECTOR \(folder.railLabel)")
            return
        }
        await syncSelectedFolder()
    }

    func selectMessage(_ header: MailHeader) async {
        selectedMessageID = header.id
        bodyError = nil
        if selectedAccount?.isDemo == true {
            body = demoBodies[header.folderPath]?[header.uid]
            if var updated = body, !updated.header.flags.seen {
                updated.header.flags.seen = true
                demoBodies[header.folderPath]?[header.uid] = updated
                replaceHeader(updated.header)
                body = updated
            }
            return
        }
        if body?.header.id != header.id {
            body = MailBody(header: header, text: header.snippet, html: nil, attachments: [], rawHeaders: "")
        }
        bodyLoadTask?.cancel()
        let task = Task { [weak self] in
            await self?.loadBody(header, markSeen: true)
            return
        }
        bodyLoadTask = task
        await task.value
    }

    func sync() async {
        guard let account = selectedAccount else { return }
        if account.isDemo {
            refreshDemoFolder()
            flash("DEMO BUFFER REFRESHED")
            return
        }
        await connectAndSync(account)
    }

    // MARK: - Compose / flags

    func beginCompose(_ mode: ComposeDraft.Mode = .new) {
        guard let account = selectedAccount else { return }
        setPane(.mail)
        var draft = ComposeDraft(mode: mode)
        if mode == .new {
            compose = draft
            return
        }
        guard let header = selectedHeader else { return }
        let opened = body
        switch mode {
        case .new:
            break
        case .reply, .replyAll:
            let origin = header.from.first?.formatted ?? ""
            draft.to = origin
            if mode == .replyAll {
                var extras = header.to + header.cc
                extras.removeAll { $0.email.lowercased() == account.email.lowercased() }
                extras.removeAll { $0.email.lowercased() == header.from.first?.email.lowercased() }
                draft.cc = extras.map(\.formatted).joined(separator: ", ")
            }
            draft.subject = replySubject(header.subject)
            draft.inReplyTo = header.messageID
            draft.references = [header.inReplyTo, header.messageID].compactMap { $0 }.joined(separator: " ")
            draft.body = quotedBody(header: header, text: opened?.text ?? header.snippet)
        case .forward:
            draft.subject = forwardSubject(header.subject)
            draft.body = forwardedBody(header: header, text: opened?.text ?? header.snippet)
        }
        compose = draft
    }

    func cancelCompose() {
        compose = nil
    }

    func sendCompose() async {
        guard let draft = compose, let account = selectedAccount else { return }
        let to = MailAddress.parseList(draft.to)
        let cc = MailAddress.parseList(draft.cc)
        let bcc = MailAddress.parseList(draft.bcc)
        guard !to.isEmpty || !cc.isEmpty || !bcc.isEmpty else {
            flash("NO RECIPIENTS")
            return
        }
        let from = MailAddress.fromEmail(account.email, name: account.displayName)
        let outbound = OutboundMessage(
            from: from,
            to: to,
            cc: cc,
            bcc: bcc,
            subject: draft.subject,
            body: draft.body,
            inReplyTo: draft.inReplyTo,
            references: draft.references
        )
        if account.isDemo {
            appendDemoSent(outbound, account: account)
            if let header = selectedHeader, draft.mode == .reply || draft.mode == .replyAll {
                await setFlag(header, answered: true)
            }
            compose = nil
            flash("TRANSMISSION LOGGED TO SENT")
            return
        }
        guard let password = await KeychainStore.password(for: account.id), !password.isEmpty else {
            flash("NO ACCESS CODE IN KEYCHAIN")
            dialog = .accountSetup(account)
            return
        }
        isBusy = true
        flash("TRANSMITTING…")
        do {
            try await SMTPClient.send(account: account, password: password, message: outbound)
            compose = nil
            flash("TRANSMISSION SENT")
            if let sent = folders.first(where: { $0.role == .sent }) {
                do {
                    try await runIMAP { try await imap.append(to: sent.path, rfc822: outbound.rfc822(), flags: "\\Seen") }
                } catch {
                    flash("SENT — SENT-FOLDER COPY FAILED")
                }
            }
            if let header = selectedHeader, draft.mode == .reply || draft.mode == .replyAll {
                try? await runIMAP { try await imap.storeFlags(uid: header.uid, add: ["\\Answered"]) }
            }
            await syncSelectedFolder()
        } catch {
            flash("TRANSMIT FAILED: \(error.localizedDescription.uppercased())")
            linkState = .alert
        }
        isBusy = false
    }

    func toggleRead(_ header: MailHeader? = nil) async {
        guard let header = header ?? selectedHeader else { return }
        await setFlag(header, seen: !header.flags.seen)
    }

    func toggleFlag(_ header: MailHeader? = nil) async {
        guard let header = header ?? selectedHeader else { return }
        await setFlag(header, flagged: !header.flags.flagged)
    }

    func markAllRead() async {
        for header in headers where !header.flags.seen {
            await setFlag(header, seen: true)
        }
        flash("ALL TRAFFIC MARKED READ")
    }

    func requestPurge() {
        guard selectedHeader != nil else { return }
        dialog = .confirmPurge
    }

    func confirmPurge() async {
        dialog = .none
        guard let header = selectedHeader else { return }
        if selectedAccount?.isDemo == true {
            moveDemo(header, to: DemoMailbox.trash)
            flash("TRANSMISSION PURGED")
            return
        }
        do {
            if let trash = folders.first(where: { $0.role == .trash }), header.folderPath != trash.path {
                try await runIMAP { try await imap.move(uid: header.uid, to: trash.path) }
            } else {
                try await runIMAP { try await imap.delete(uid: header.uid) }
            }
            headers.removeAll { $0.id == header.id }
            if selectedMessageID == header.id {
                selectedMessageID = visibleHeaders.first?.id
                body = nil
                if let next = selectedHeader {
                    await selectMessage(next)
                }
            }
            flash("TRANSMISSION PURGED")
        } catch {
            flash("PURGE FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    func requestPurgeAll() {
        guard !headers.isEmpty else { return }
        dialog = .confirmPurgeAll
    }

    func confirmPurgeAll() async {
        dialog = .none
        guard let folder = selectedFolder else { return }
        let count = headers.count
        if selectedAccount?.isDemo == true {
            if currentFolderIsDisposable {
                emptyDemoFolder(folder.path)
                flash("SECTOR PURGED")
            } else if let trash = trashFolder {
                let snapshot = headers
                for header in snapshot { moveDemo(header, to: trash.path) }
                flash("\(count) MOVED TO TRASH")
            }
            return
        }
        isBusy = true
        flash("PURGING SECTOR…")
        do {
            try await runIMAP {
                _ = try await imap.select(folder.path)
                if folder.role == .trash || folder.role == .junk {
                    try await imap.expungeAll()
                } else if let trash = trashFolder {
                    try await imap.moveAll(to: trash.path)
                } else {
                    try await imap.expungeAll()
                }
            }
            clearLocalFolder(folder.path)
            if let trash = trashFolder, folder.role != .trash {
                updateFolderCounts(path: trash.path, exists: trash.exists + count, unseen: trash.unseen)
            }
            flash(currentFolderIsDisposable ? "SECTOR EMPTIED" : "\(count) MOVED TO TRASH")
            await syncSelectedFolder()
        } catch {
            flash("PURGE ALL FAILED: \(error.localizedDescription.uppercased())")
        }
        isBusy = false
    }

    func requestEmptyTrash() {
        guard trashFolder != nil else {
            flash("NO TRASH SECTOR")
            return
        }
        dialog = .confirmEmptyTrash
    }

    func confirmEmptyTrash() async {
        dialog = .none
        await emptySpecialFolder(role: .trash, label: "TRASH")
    }

    func requestEmptySpam() {
        guard spamFolder != nil else {
            flash("NO SPAM SECTOR")
            return
        }
        dialog = .confirmEmptySpam
    }

    func confirmEmptySpam() async {
        dialog = .none
        await emptySpecialFolder(role: .junk, label: "SPAM")
    }

    func moveSelectedToSpam() async {
        guard let spam = spamFolder else {
            flash("NO SPAM SECTOR")
            return
        }
        guard let header = selectedHeader else { return }
        await moveMessage(header, to: spam, successFlash: "MOVED TO SPAM")
    }

    func requestMoveToFolder(for header: MailHeader? = nil) {
        if let header {
            selectedMessageID = header.id
        }
        guard selectedHeader != nil else { return }
        if filingDestinations.isEmpty {
            flash("NO PERSONAL SECTORS")
            return
        }
        dialog = .moveToFolder
    }

    func moveSelected(to folder: MailFolder) async {
        dialog = .none
        guard let header = selectedHeader else { return }
        await moveMessage(header, to: folder, successFlash: "FILED TO \(folder.filingLabel)")
    }

    func moveMessage(_ header: MailHeader, to folder: MailFolder, successFlash: String? = nil) async {
        let banner = successFlash ?? "FILED TO \(folder.filingLabel)"
        guard header.folderPath != folder.path else {
            flash("ALREADY IN \(folder.filingLabel)")
            return
        }
        if selectedAccount?.isDemo == true {
            moveDemo(header, to: folder.path)
            flash(banner)
            return
        }
        let wasSelected = selectedMessageID == header.id
        let removed = header
        headers.removeAll { $0.id == header.id }
        updateFolderCounts(
            path: folder.path,
            exists: folder.exists + 1,
            unseen: folder.unseen + (header.flags.seen ? 0 : 1)
        )
        if let path = selectedFolderPath {
            updateFolderCounts(
                path: path,
                exists: headers.count,
                unseen: headers.filter { !$0.flags.seen }.count
            )
        }
        if wasSelected {
            selectedMessageID = visibleHeaders.first?.id
            if let next = selectedHeader {
                let cached = await MailBodyLoader.loadCachedBody(for: next)
                if selectedMessageID == next.id {
                    if let cached {
                        applyParsedBody(cached)
                    } else {
                        body = MailBody(header: next, text: next.snippet, html: nil, attachments: [], rawHeaders: "")
                    }
                }
            } else {
                body = nil
            }
        }
        flash(banner)
        do {
            try await runIMAP { try await imap.move(uid: removed.uid, to: folder.path) }
            if wasSelected, let next = selectedHeader {
                await loadBody(next, markSeen: false)
            }
        } catch {
            headers.append(removed)
            headers.sort { $0.date > $1.date }
            if wasSelected {
                selectedMessageID = removed.id
                body = MailBody(header: removed, text: removed.snippet, html: nil, attachments: [], rawHeaders: "")
            }
            flash("FILE FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    private func emptySpecialFolder(role: FolderRole, label: String) async {
        guard let folder = folders.first(where: { $0.role == role }) else {
            flash("NO \(label) SECTOR")
            return
        }
        if selectedAccount?.isDemo == true {
            emptyDemoFolder(folder.path)
            if selectedFolderPath != folder.path {
                selectedFolderPath = folder.path
                refreshDemoFolder()
            }
            flash("\(label) EMPTIED")
            return
        }
        isBusy = true
        flash("EMPTYING \(label)…")
        do {
            try await runIMAP {
                _ = try await imap.select(folder.path)
                try await imap.expungeAll()
            }
            selectedFolderPath = folder.path
            clearLocalFolder(folder.path)
            flash("\(label) EMPTIED")
            await syncSelectedFolder()
        } catch {
            flash("EMPTY \(label) FAILED: \(error.localizedDescription.uppercased())")
        }
        isBusy = false
    }

    private func clearLocalFolder(_ path: String) {
        if let account = selectedAccount {
            MailCache.clearFolder(accountID: account.id, path: path)
        }
        if selectedFolderPath == path {
            headers = []
            selectedMessageID = nil
            body = nil
            bodyError = nil
        }
        updateFolderCounts(path: path, exists: 0, unseen: 0)
    }

    private func emptyDemoFolder(_ path: String) {
        demoBodies[path] = [:]
        folders = folders.map { item in
            var next = item
            let items = demoBodies[item.path] ?? [:]
            next.exists = items.count
            next.unseen = items.values.filter { !$0.header.flags.seen }.count
            return next
        }
        if selectedFolderPath == path {
            refreshDemoFolder()
        }
    }

    func selectNeighbor(offset: Int) async {
        let list = visibleHeaders
        guard !list.isEmpty else { return }
        let index = list.firstIndex(where: { $0.id == selectedMessageID }) ?? -1
        let next = min(max(index + offset, 0), list.count - 1)
        await selectMessage(list[next])
    }

    func copySelected() {
        guard let header = selectedHeader else { return }
        let text = """
        FROM: \(header.from.map(\.formatted).joined(separator: ", "))
        TO: \(header.to.map(\.formatted).joined(separator: ", "))
        SUBJECT: \(header.subjectLine)
        STARDATE: \(Stardate.formatDay(mode: stardateMode, from: header.date, useUTC: useUTC))

        \(body?.text ?? header.snippet)
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flashCopied = true
        flash("COPIED TO BUFFER")
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            flashCopied = false
        }
    }

    func saveAttachment(_ attachment: MailAttachment) {
        Task { await storeAttachment(attachment) }
    }

    private func storeAttachment(_ attachment: MailAttachment) async {
        var payload = attachment.data
        if payload.isEmpty, let section = attachment.section, let header = selectedHeader {
            do {
                let raw = try await runIMAP { try await imap.fetchSection(uid: header.uid, path: section) }
                payload = MIMEParser.decodeBinaryPart(raw, encoding: attachment.encoding)
            } catch {
                flash("ATTACHMENT FETCH FAILED")
                return
            }
        }
        guard !payload.isEmpty else {
            flash("ATTACHMENT EMPTY")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.filename
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? payload.write(to: url)
            flash("ATTACHMENT STORED")
        }
    }

    func setStardateMode(_ mode: StardateMode) {
        stardateMode = mode
        stardatePreferences.mode = mode
    }

    func cycleStardateMode() {
        setStardateMode(stardateMode == .tng ? .modern : .tng)
    }

    func setUseUTC(_ value: Bool) {
        useUTC = value
        stardatePreferences.useUTC = value
    }

    func toggleUTC() {
        setUseUTC(!useUTC)
    }

    func beginAddAccount() {
        dialog = .accountSetup(.blank())
    }

    func beginEditAccount() {
        guard let account = selectedAccount, !account.isDemo else {
            beginAddAccount()
            return
        }
        dialog = .accountSetup(account)
    }

    func requestRemoveAccount() {
        guard let account = selectedAccount, !account.isDemo else { return }
        dialog = .confirmRemoveAccount
    }

    func confirmRemoveAccount() async {
        dialog = .none
        guard let account = selectedAccount, !account.isDemo else { return }
        if connectedAccountID == account.id {
            await imap.disconnect()
            connectedAccountID = nil
        }
        KeychainStore.deletePassword(for: account.id)
        MailCache.removeAccount(account.id)
        accounts.removeAll { $0.id == account.id }
        persistAccounts()
        if let next = accounts.first {
            await selectAccount(next)
        }
        flash("STATION REMOVED")
    }

    func saveAccount(_ account: MailAccount, password: String, testFirst: Bool) async {
        var next = account
        if next.username.trimmingCharacters(in: .whitespaces).isEmpty {
            next.username = next.email
        }
        if next.displayName.trimmingCharacters(in: .whitespaces).isEmpty {
            next.displayName = next.email
        }
        if next.email.isEmpty || next.imapHost.isEmpty || next.smtpHost.isEmpty {
            flash("STATION RECORD INCOMPLETE")
            return
        }
        let secret = KeychainStore.normalize(
            password.isEmpty ? (await KeychainStore.password(for: next.id) ?? "") : password
        )
        if secret.isEmpty {
            flash("ACCESS CODE REQUIRED")
            return
        }
        if testFirst {
            isBusy = true
            flash("PROBING LINK…")
            do {
                try await Task.detached(priority: .userInitiated) {
                    let client = IMAPClient()
                    try await client.testLogin(account: next, password: secret)
                    try await SMTPClient.test(account: next, password: secret)
                }.value
                flash("LINK NOMINAL")
            } catch {
                flash("PROBE FAILED: \(error.localizedDescription.uppercased())")
                isBusy = false
                return
            }
            isBusy = false
        }
        if !(await KeychainStore.savePassword(secret, accountID: next.id)) {
            flash("KEYCHAIN SAVE FAILED — RE-ENTER ACCESS CODE AFTER REBUILD")
        }
        if let index = accounts.firstIndex(where: { $0.id == next.id }) {
            accounts[index] = next
        } else {
            accounts.append(next)
        }
        persistAccounts()
        dialog = .none
        await connectWithSecret(next, password: secret)
        flash("STATION ENGAGED")
    }

    func handleAction(_ raw: String?) {
        guard let raw, let action = MailAction(rawValue: raw) else { return }
        Task {
            switch action {
            case .compose: beginCompose(.new)
            case .reply: beginCompose(.reply)
            case .replyAll: beginCompose(.replyAll)
            case .forward: beginCompose(.forward)
            case .delete:
                if pane == .roster { requestDeleteContact() } else { requestPurge() }
            case .toggleRead: await toggleRead()
            case .toggleFlag: await toggleFlag()
            case .sync: await sync()
            case .focusSearch: break
            case .nextMessage:
                if pane == .roster { roster.selectNeighbor(offset: 1) }
                else { await selectNeighbor(offset: 1) }
            case .prevMessage:
                if pane == .roster { roster.selectNeighbor(offset: -1) }
                else { await selectNeighbor(offset: -1) }
            case .toggleStardate: cycleStardateMode()
            case .toggleUTC: toggleUTC()
            case .accounts: beginEditAccount()
            case .inbox:
                setPane(.mail)
                if let inbox = folders.first(where: { $0.role == .inbox }) {
                    await selectFolder(inbox)
                }
            case .markAllRead: await markAllRead()
            case .deleteAll: requestPurgeAll()
            case .emptyTrash: requestEmptyTrash()
            case .emptySpam: requestEmptySpam()
            case .moveToSpam: await moveSelectedToSpam()
            case .moveToFolder: requestMoveToFolder()
            case .showMail: setPane(.mail)
            case .showRoster: setPane(.roster)
            case .newContact: createContact()
            case .importMacOS: await importMacOSContacts()
            case .importContacts: importContactFiles()
            case .exportContact: exportSelectedContact()
            case .addOrigin: addOriginAsContact()
            case .deleteContact: requestDeleteContact()
            }
        }
    }

    func flash(_ message: String) {
        statusMessage = message
    }

    func setPane(_ pane: StationPane) {
        self.pane = pane
        StationPreferences.defaults.set(pane.rawValue, forKey: "lcars.mail.pane")
        if pane == .roster {
            flash("ROSTER \(roster.contacts.count) PERSONNEL")
        }
    }

    func createContact() {
        setPane(.roster)
        _ = roster.create()
        flash("NEW PERSONNEL RECORD")
    }

    func updateContact(_ mutate: (inout ContactRecord) -> Void) {
        guard var contact = roster.selected else { return }
        mutate(&contact)
        roster.update(contact)
    }

    func requestDeleteContact() {
        guard roster.selected != nil else { return }
        dialog = .confirmDeleteContact
    }

    func confirmDeleteContact() {
        dialog = .none
        roster.deleteSelected()
        flash("PERSONNEL RECORD PURGED")
    }

    func appendComposeRecipient(_ contact: ContactRecord, field: ComposeField) {
        guard var draft = compose else {
            composeTo(contact)
            return
        }
        let address = contact.formattedAddress
        func merge(_ existing: String) -> String {
            let already = MailAddress.parseList(existing).contains {
                $0.email.lowercased() == contact.primaryEmail.lowercased() && !contact.primaryEmail.isEmpty
            }
            if already { return existing }
            let trimmed = existing.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return address }
            let parts = existing.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if let last = parts.last, !last.isEmpty, !last.contains("@") {
                let head = parts.dropLast().filter { !$0.isEmpty }
                return (head + [address]).joined(separator: ", ")
            }
            return trimmed + ", " + address
        }
        switch field {
        case .to: draft.to = merge(draft.to)
        case .cc: draft.cc = merge(draft.cc)
        case .bcc: draft.bcc = merge(draft.bcc)
        }
        compose = draft
    }

    func composeTo(_ contact: ContactRecord) {
        if compose != nil {
            appendComposeRecipient(contact, field: .to)
            setPane(.mail)
            flash("DESTINATION SET FROM ROSTER")
            return
        }
        var draft = ComposeDraft(mode: .new)
        draft.to = contact.formattedAddress
        compose = draft
        setPane(.mail)
        flash("DESTINATION SET FROM ROSTER")
    }

    func copyContact(_ contact: ContactRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(contact.formattedAddress, forType: .string)
        flashCopied = true
        flash("ADDRESS COPIED TO BUFFER")
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            flashCopied = false
        }
    }

    func addOriginAsContact() {
        guard let header = selectedHeader else {
            flash("NO ORIGIN TO STORE")
            return
        }
        let added = roster.add(from: header.from + header.to + header.cc, source: .message)
        setPane(.roster)
        flash(added > 0 ? "STORED \(added) FROM TRANSMISSION" : "ORIGIN ALREADY ON ROSTER")
    }

    func importMacOSContacts() async {
        setPane(.roster)
        isBusy = true
        flash("RECEIVING MACOS CONTACTS…")
        do {
            let result = try await roster.importMacOS()
            var message = "MACOS \(result.scanned) ACQUIRED — \(result.added) NEW, \(result.updated) MERGED — \(roster.contacts.count) ON FILE"
            if result.limitedAccess {
                message += " — GRANT FULL CONTACTS ACCESS IN SYSTEM SETTINGS"
            }
            flash(message)
        } catch {
            flash("MACOS IMPORT FAILED: \(error.localizedDescription.uppercased())")
        }
        isBusy = false
    }

    func importContactFiles() {
        setPane(.roster)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.vCard, .commaSeparatedText, .plainText]
        panel.message = "Receive personnel from vCard or CSV"
        panel.prompt = "Receive"
        guard panel.runModal() == .OK else { return }
        do {
            let result = try roster.importFiles(panel.urls)
            flash("RECEIVED \(result.scanned) — \(result.added) NEW, \(result.updated) MERGED — \(roster.contacts.count) ON FILE")
        } catch {
            flash("IMPORT FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    func exportSelectedContact() {
        let records = roster.selected.map { [$0] } ?? roster.visible
        guard !records.isEmpty else {
            flash("NO PERSONNEL TO TRANSMIT")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.vCard]
        panel.nameFieldStringValue = records.count == 1
            ? "\(records[0].displayName).vcf"
            : "lcars-roster.vcf"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try roster.exportVCard(contacts: records, to: url)
            flash("ROSTER TRANSMITTED")
        } catch {
            flash("TRANSMIT FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    // MARK: - Live IMAP

    private func connectAndSync(_ account: MailAccount, password provided: String? = nil) async {
        var password = provided.flatMap { KeychainStore.normalize($0) }.flatMap { $0.isEmpty ? nil : $0 }
        if password == nil {
            password = await KeychainStore.password(for: account.id)
        }
        guard let password, !password.isEmpty else {
            linkState = .offline
            flash("ACCESS CODE MISSING — OPEN STATION")
            folders = []
            headers = []
            dialog = .accountSetup(account)
            return
        }
        syncGeneration += 1
        let generation = syncGeneration
        isBusy = true
        linkState = .acquiring
        flash("ESTABLISHING SUBSPACE LINK…")
        defer {
            if generation == syncGeneration { isBusy = false }
        }
        do {
            try await openLink(account, password: password, force: connectedAccountID != account.id)
            if generation != syncGeneration { return }
            let listed = try await imap.listFolders()
            folders = listed
                .filter(\.selectable)
                .map { mapFolder($0) }
                .sorted(by: folderSort)
            if selectedFolderPath == nil || !folders.contains(where: { $0.path == selectedFolderPath }) {
                selectedFolderPath = folders.first(where: { $0.role == .inbox })?.path ?? folders.first?.path
            }
            flash("LINK ESTABLISHED")
            linkState = .linked
            await syncSelectedFolder()
        } catch {
            if generation != syncGeneration { return }
            linkState = .alert
            connectedAccountID = nil
            flash("LINK FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    private func openLink(_ account: MailAccount, password: String, force: Bool) async throws {
        if force || connectedAccountID != account.id {
            await imap.disconnect()
            try await imap.connect(account: account, password: password)
            connectedAccountID = account.id
        }
    }

    private func runIMAP<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch {
            guard isDropError(error), let account = selectedAccount, !account.isDemo,
                  let password = await KeychainStore.password(for: account.id) else {
                throw error
            }
            flash("REESTABLISHING LINK…")
            linkState = .acquiring
            connectedAccountID = nil
            try await openLink(account, password: password, force: true)
            if let path = selectedFolderPath {
                _ = try await imap.select(path)
            }
            linkState = .linked
            return try await work()
        }
    }

    private func isDropError(_ error: Error) -> Bool {
        if let mail = error as? MailConnectionError { return mail.isDrop }
        let text = error.localizedDescription.lowercased()
        return text.contains("link closed")
            || text.contains("link dropped")
            || text.contains("timed out")
            || text.contains("link timed out")
            || text.contains("9806")
            || text.contains("not connected")
            || text.contains("no comms link")
    }

    private func syncSelectedFolder() async {
        guard let account = selectedAccount, !account.isDemo, let path = selectedFolderPath else { return }
        folderSyncGeneration += 1
        let generation = folderSyncGeneration
        let cached = MailCache.loadHeaders(accountID: account.id, path: path)
        if let cached {
            headers = cached.headers
            if selectedMessageID == nil {
                selectedMessageID = visibleHeaders.first?.id
            }
            if let header = selectedHeader {
                await applyCachedBodyIfAvailable(for: header)
            }
        }
        if generation != folderSyncGeneration { return }
        let hadCache = cached != nil && !(cached?.headers.isEmpty ?? true)
        if !hadCache {
            isBusy = true
            flash("SCANNING \(selectedFolder?.railLabel ?? "SECTOR")…")
        }
        defer {
            if generation == folderSyncGeneration { isBusy = false }
        }
        do {
            let selected = try await runIMAP { try await imap.select(path) }
            guard generation == folderSyncGeneration, selectedFolderPath == path else { return }
            let mapped: [MailHeader]
            if hadCache, let cached, cached.uidValidity == selected.uidValidity {
                do {
                    mapped = try await refreshHeaders(
                        cached: cached.headers,
                        account: account,
                        path: path
                    )
                } catch {
                    let fetched = try await runIMAP { try await imap.fetchHeaders() }
                    mapped = fetched.map { mapHeader($0, account: account, folder: path) }
                }
            } else {
                let fetched = try await runIMAP { try await imap.fetchHeaders() }
                mapped = fetched.map { mapHeader($0, account: account, folder: path) }
            }
            guard generation == folderSyncGeneration, selectedFolderPath == path else { return }
            headers = mapped
            MailCache.saveHeaders(mapped, accountID: account.id, path: path, uidValidity: selected.uidValidity)
            updateFolderCounts(path: path, exists: selected.exists, unseen: mapped.filter { !$0.flags.seen }.count)
            if selectedMessageID == nil || !headers.contains(where: { $0.id == selectedMessageID }) {
                selectedMessageID = visibleHeaders.first?.id
            }
            if let header = selectedHeader {
                await applyCachedBodyIfAvailable(for: header)
            }
            guard generation == folderSyncGeneration, selectedFolderPath == path else { return }
            flash("\(mapped.count) TRANSMISSIONS")
            linkState = .linked
        } catch {
            guard generation == folderSyncGeneration else { return }
            linkState = .alert
            flash("SCAN FAILED: \(error.localizedDescription.uppercased())")
        }
    }

    private func refreshHeaders(cached: [MailHeader], account: MailAccount, path: String) async throws -> [MailHeader] {
        let lowest = cached.map(\.uid).min() ?? 1
        let highest = cached.map(\.uid).max() ?? 0
        var byUID = Dictionary(uniqueKeysWithValues: cached.map { ($0.uid, $0) })
        if highest >= lowest {
            let flags = try await runIMAP { try await imap.fetchFlags(from: lowest, to: highest) }
            for (uid, flag) in flags {
                if var header = byUID[uid] {
                    header.flags = flag
                    byUID[uid] = header
                }
            }
        }
        if highest > 0 {
            let newer = try await runIMAP { try await imap.fetchHeaders(afterUID: highest) }
            for header in newer.map({ mapHeader($0, account: account, folder: path) }) {
                byUID[header.uid] = header
            }
        }
        return byUID.values.sorted { $0.date > $1.date }
    }

    private func loadBody(_ header: MailHeader, markSeen: Bool) async {
        guard !Task.isCancelled, selectedMessageID == header.id else { return }
        bodyError = nil
        let cachedBody = await MailBodyLoader.loadCachedBody(for: header)
        guard !Task.isCancelled, selectedMessageID == header.id else { return }

        if var cached = cachedBody {
            applyParsedBody(cached)
            if cached.attachments.isEmpty && header.hasAttachment {
                do {
                    let placeholders = try await runIMAP { try await imap.fetchAttachmentPlaceholders(uid: header.uid) }
                    guard !Task.isCancelled, selectedMessageID == header.id else { return }
                    if !placeholders.isEmpty {
                        cached.attachments = placeholders
                        cached.header.hasAttachment = true
                        applyParsedBody(cached)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    // Keep the readable body; attachment list can refresh on the next open.
                }
            }
            MailBodyLoader.saveDisplayBody(cached)
        } else {
            do {
                let parsed = try await MailBodyLoader.fetchBody(for: header) {
                    try await runIMAP { try await imap.fetchDisplayBody(uid: header.uid) }
                }
                guard !Task.isCancelled, selectedMessageID == header.id else { return }
                MailBodyLoader.saveDisplayBody(parsed)
                applyParsedBody(parsed)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, selectedMessageID == header.id else { return }
                bodyError = error.localizedDescription
                body = MailBody(header: header, text: header.snippet, html: nil, attachments: [], rawHeaders: "")
                flash("BODY ACQUIRE FAILED: \(error.localizedDescription.uppercased())")
            }
        }
        if markSeen, !header.flags.seen, !Task.isCancelled, selectedMessageID == header.id {
            Task { await setFlag(header, seen: true) }
        }
    }

    private func applyCachedBodyIfAvailable(for header: MailHeader) async {
        if let cached = await MailBodyLoader.loadCachedBody(for: header),
           !Task.isCancelled, selectedMessageID == header.id {
            applyParsedBody(cached)
        }
    }

    private func applyParsedBody(_ parsed: MailBody) {
        let next = MailBodyLoader.bodyForDisplay(parsed)
        body = next
        if next.html != nil && next.text.count < 40 {
            readerMode = .visual
        }
        replaceHeader(next.header)
    }

    private func setFlag(_ header: MailHeader, seen: Bool? = nil, flagged: Bool? = nil, answered: Bool? = nil) async {
        var updated = header
        var add: [String] = []
        var remove: [String] = []
        if let seen {
            updated.flags.seen = seen
            if seen { add.append("\\Seen") } else { remove.append("\\Seen") }
        }
        if let flagged {
            updated.flags.flagged = flagged
            if flagged { add.append("\\Flagged") } else { remove.append("\\Flagged") }
        }
        if let answered {
            updated.flags.answered = answered
            if answered { add.append("\\Answered") } else { remove.append("\\Answered") }
        }
        replaceHeader(updated)
        if body?.header.id == updated.id {
            body?.header = updated
        }
        if selectedAccount?.isDemo == true {
            if var stored = demoBodies[updated.folderPath]?[updated.uid] {
                stored.header = updated
                demoBodies[updated.folderPath]?[updated.uid] = stored
            }
            return
        }
        do {
            try await runIMAP { try await imap.storeFlags(uid: updated.uid, add: add, remove: remove) }
        } catch {
            flash("FLAG UPDATE FAILED")
        }
    }

    private func replaceHeader(_ header: MailHeader) {
        if let index = headers.firstIndex(where: { $0.id == header.id }) {
            headers[index] = header
        }
        if let path = selectedFolderPath {
            updateFolderCounts(path: path, exists: headers.count, unseen: headers.filter { !$0.flags.seen }.count)
        }
    }

    private func updateFolderCounts(path: String, exists: Int, unseen: Int) {
        if let index = folders.firstIndex(where: { $0.path == path }) {
            folders[index].exists = exists
            folders[index].unseen = unseen
        }
    }

    private func mapFolder(_ listed: IMAPListMailbox) -> MailFolder {
        let decoded = ModifiedUTF7.decode(listed.path)
        let name = decoded.split(separator: listed.delimiter.first ?? "/").last.map(String.init) ?? decoded
        return MailFolder(
            path: listed.path,
            delimiter: listed.delimiter,
            displayName: name,
            role: folderRole(path: listed.path, flags: listed.flags, name: name),
            unseen: 0,
            exists: 0,
            selectable: listed.selectable
        )
    }

    private func isUserFilingDestination(_ folder: MailFolder) -> Bool {
        guard folder.selectable, folder.role == .other else { return false }
        let lower = folder.path.lowercased()
        if lower.hasPrefix("[gmail]") || lower.hasPrefix("[google mail]") { return false }
        if lower == "notes" || lower.contains("all mail") || lower.contains("chats") { return false }
        return true
    }

    private func folderRole(path: String, flags: [String], name: String) -> FolderRole {
        let upperFlags = flags.map { $0.uppercased() }
        if upperFlags.contains("\\INBOX") || path.uppercased() == "INBOX" { return .inbox }
        if upperFlags.contains("\\SENT") { return .sent }
        if upperFlags.contains("\\DRAFTS") { return .drafts }
        if upperFlags.contains("\\TRASH") { return .trash }
        if upperFlags.contains("\\JUNK") || upperFlags.contains("\\SPAM") { return .junk }
        if upperFlags.contains("\\ARCHIVE") { return .archive }
        if upperFlags.contains("\\FLAGGED") { return .flagged }
        let last = name.lowercased()
        if matchesFolderName(last, ["sent", "sent mail", "sent-mail", "sent items"]) { return .sent }
        if matchesFolderName(last, ["drafts", "draft"]) { return .drafts }
        if matchesFolderName(last, ["trash", "deleted", "deleted items", "bin"]) { return .trash }
        if matchesFolderName(last, ["junk", "spam", "junk e-mail", "bulk mail"]) { return .junk }
        if matchesFolderName(last, ["archive", "archived"]) { return .archive }
        if matchesFolderName(last, ["flagged", "starred", "starred mail"]) { return .flagged }
        if last == "inbox" { return .inbox }
        return .other
    }

    private func matchesFolderName(_ name: String, _ tokens: [String]) -> Bool {
        tokens.contains(name)
    }

    private func folderSort(_ lhs: MailFolder, _ rhs: MailFolder) -> Bool {
        let order: [FolderRole] = [.inbox, .flagged, .drafts, .sent, .archive, .junk, .trash, .other]
        let l = order.firstIndex(of: lhs.role) ?? 99
        let r = order.firstIndex(of: rhs.role) ?? 99
        if l != r { return l < r }
        return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
    }

    private func mapHeader(_ fetched: IMAPFetchHeader, account: MailAccount, folder: String) -> MailHeader {
        MailHeader(
            accountID: account.id,
            folderPath: folder,
            uid: fetched.uid,
            subject: fetched.subject,
            from: fetched.from,
            to: fetched.to,
            cc: fetched.cc,
            date: fetched.date,
            flags: fetched.flags,
            size: fetched.size,
            snippet: "",
            hasAttachment: fetched.hasAttachment,
            messageID: fetched.messageID,
            inReplyTo: fetched.inReplyTo
        )
    }

    // MARK: - Demo

    private func loadDemo(_ account: MailAccount) {
        linkState = .demo
        var seeded: [String: [UInt32: MailBody]] = [:]
        for body in DemoMailbox.seedMessages(account: account) {
            seeded[body.header.folderPath, default: [:]][body.header.uid] = body
        }
        demoBodies = seeded
        folders = DemoMailbox.folders().map { folder in
            var next = folder
            let items = seeded[folder.path] ?? [:]
            next.exists = items.count
            next.unseen = items.values.filter { !$0.header.flags.seen }.count
            return next
        }
        selectedFolderPath = DemoMailbox.inbox
        refreshDemoFolder()
        flash("DEMO BUFFER ONLINE")
    }

    private func refreshDemoFolder() {
        guard let path = selectedFolderPath else { return }
        headers = (demoBodies[path] ?? [:]).values.map(\.header).sorted { $0.date > $1.date }
        updateFolderCounts(
            path: path,
            exists: headers.count,
            unseen: headers.filter { !$0.flags.seen }.count
        )
        if selectedMessageID == nil || !headers.contains(where: { $0.id == selectedMessageID }) {
            selectedMessageID = visibleHeaders.first?.id
        }
        if let header = selectedHeader {
            body = demoBodies[header.folderPath]?[header.uid]
        }
    }

    private func moveDemo(_ header: MailHeader, to folder: String) {
        guard var stored = demoBodies[header.folderPath]?[header.uid] else { return }
        var origin = demoBodies[header.folderPath] ?? [:]
        origin.removeValue(forKey: header.uid)
        demoBodies[header.folderPath] = origin
        stored.header.folderPath = folder
        stored.header.flags.deleted = folder == DemoMailbox.trash
        demoBodies[folder, default: [:]][stored.header.uid] = stored
        folders = folders.map { item in
            var next = item
            let items = demoBodies[item.path] ?? [:]
            next.exists = items.count
            next.unseen = items.values.filter { !$0.header.flags.seen }.count
            return next
        }
        refreshDemoFolder()
        selectedMessageID = visibleHeaders.first?.id
        if let next = selectedHeader {
            body = demoBodies[next.folderPath]?[next.uid]
        } else {
            body = nil
        }
    }

    private func appendDemoSent(_ message: OutboundMessage, account: MailAccount) {
        nextDemoUID += 1
        var flags = MailFlags()
        flags.seen = true
        let header = MailHeader(
            accountID: account.id,
            folderPath: DemoMailbox.sent,
            uid: nextDemoUID,
            subject: message.subject,
            from: [message.from],
            to: message.to,
            cc: message.cc,
            date: Date(),
            flags: flags,
            size: message.body.utf8.count,
            snippet: message.body.split(separator: "\n").first.map(String.init) ?? "",
            hasAttachment: false,
            messageID: "<demo-sent-\(nextDemoUID)@lcars.local>",
            inReplyTo: message.inReplyTo
        )
        let body = MailBody(header: header, text: message.body, html: nil, attachments: [], rawHeaders: "")
        demoBodies[DemoMailbox.sent, default: [:]][header.uid] = body
        if selectedFolderPath == DemoMailbox.sent {
            refreshDemoFolder()
        } else {
            updateFolderCounts(
                path: DemoMailbox.sent,
                exists: (demoBodies[DemoMailbox.sent] ?? [:]).count,
                unseen: 0
            )
        }
    }

    private func replySubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        if trimmed.uppercased().hasPrefix("RE:") { return trimmed }
        return "Re: \(trimmed)"
    }

    private func forwardSubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        if trimmed.uppercased().hasPrefix("FWD:") || trimmed.uppercased().hasPrefix("FW:") { return trimmed }
        return "Fwd: \(trimmed)"
    }

    private func quotedBody(header: MailHeader, text: String) -> String {
        let stamp = Stardate.earthStamp(from: header.date, useUTC: useUTC)
        let quote = text.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n")
        return "\n\nOn \(stamp), \(header.from.first?.formatted ?? "origin") wrote:\n\(quote)"
    }

    private func forwardedBody(header: MailHeader, text: String) -> String {
        """


        ---------- RELAYED TRANSMISSION ----------
        From: \(header.from.map(\.formatted).joined(separator: ", "))
        Date: \(Stardate.earthStamp(from: header.date, useUTC: useUTC))
        Subject: \(header.subjectLine)
        To: \(header.to.map(\.formatted).joined(separator: ", "))

        \(text)
        """
    }
}
