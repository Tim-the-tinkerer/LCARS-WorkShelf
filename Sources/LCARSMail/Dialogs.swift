import LCARSControls
import SwiftUI

struct MailDialogHost: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        switch store.dialog {
        case .none:
            EmptyView()
        case .accountSetup(let account):
            AccountSetupView(store: store, account: account)
        case .confirmPurge:
            confirm(
                title: "PURGE TRANSMISSION",
                message: store.currentFolderIsDisposable
                    ? "Permanently delete this transmission?"
                    : "Move this transmission to trash?",
                confirmTitle: "PURGE",
                confirmColor: LCARSColors.salmon
            ) {
                Task { await store.confirmPurge() }
            }
        case .confirmPurgeAll:
            confirm(
                title: "PURGE ALL",
                message: store.currentFolderIsDisposable
                    ? "Permanently delete every transmission in this sector?"
                    : "Move every transmission in this sector to trash?",
                confirmTitle: "PURGE ALL",
                confirmColor: LCARS.alertRed
            ) {
                Task { await store.confirmPurgeAll() }
            }
        case .confirmEmptyTrash:
            confirm(
                title: "EMPTY TRASH",
                message: "Permanently delete every transmission in trash? This cannot be undone.",
                confirmTitle: "EMPTY",
                confirmColor: LCARS.alertRed
            ) {
                Task { await store.confirmEmptyTrash() }
            }
        case .confirmEmptySpam:
            confirm(
                title: "EMPTY SPAM",
                message: "Permanently delete every transmission in spam? This cannot be undone.",
                confirmTitle: "EMPTY",
                confirmColor: LCARS.alertRed
            ) {
                Task { await store.confirmEmptySpam() }
            }
        case .confirmDeleteContact:
            confirm(
                title: "PURGE PERSONNEL",
                message: "Remove this record from the local roster? Incoming mail is not changed.",
                confirmTitle: "PURGE",
                confirmColor: LCARSColors.salmon
            ) {
                store.confirmDeleteContact()
            }
        case .moveToFolder:
            MoveToFolderView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .confirmRemoveAccount:
            confirm(
                title: "REMOVE STATION",
                message: "Delete this station record and its local cache? The mailbox on the server is not changed.",
                confirmTitle: "REMOVE",
                confirmColor: LCARS.alertRed
            ) {
                Task { await store.confirmRemoveAccount() }
            }
        case .error(let message):
            confirm(title: "ALERT", message: message, confirmTitle: "ACK", confirmColor: LCARSColors.amber, hideAbort: true) {
                store.dialog = .none
            }
        }
    }

    private func confirm(
        title: String,
        message: String,
        confirmTitle: String,
        confirmColor: Color,
        hideAbort: Bool = false,
        onConfirm: @escaping () -> Void
    ) -> some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: metrics.scaled(12)) {
                Text(title)
                    .font(metrics.font(13, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(12))
                    .padding(.vertical, metrics.scaled(6))
                    .background(confirmColor, in: Capsule())
                Text(message)
                    .font(metrics.font(11))
                    .foregroundStyle(LCARSColors.peach)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if !hideAbort {
                        Button("ABORT") { store.dialog = .none }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                    }
                    Spacer()
                    Button(confirmTitle, action: onConfirm)
                        .buttonStyle(LCARSToolbarButtonStyle(color: confirmColor))
                }
            }
            .padding(metrics.scaled(18))
            .frame(maxWidth: metrics.scaled(460))
            .background(LCARS.panel, in: RoundedRectangle(cornerRadius: metrics.scaled(16), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(16), style: .continuous)
                    .stroke(confirmColor, lineWidth: 2)
            )
        }
    }
}

struct MoveToFolderView: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics
    @State private var query = ""
    @State private var destinations: [MailFolder] = []

    private var visibleDestinations: [MailFolder] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle.isEmpty { return destinations }
        return destinations.filter { $0.filingLabel.lowercased().contains(needle) }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { store.dialog = .none }

            VStack(alignment: .leading, spacing: metrics.scaled(12)) {
                Text("FILE TRANSMISSION")
                    .font(metrics.font(13, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(12))
                    .padding(.vertical, metrics.scaled(6))
                    .background(LCARSColors.peach, in: Capsule())
                Text("Move this transmission to a sector you created.")
                    .font(metrics.font(11))
                    .foregroundStyle(LCARSColors.peach)
                    .fixedSize(horizontal: false, vertical: true)
                if destinations.count > 8 {
                    TextField("SCAN SECTORS", text: $query)
                        .textFieldStyle(.plain)
                        .font(metrics.monoFont(10))
                        .foregroundStyle(LCARSColors.amber)
                        .padding(.horizontal, metrics.scaled(10))
                        .padding(.vertical, metrics.scaled(6))
                        .background(LCARS.display, in: Capsule())
                        .overlay(Capsule().stroke(LCARSColors.orange.opacity(0.4), lineWidth: 1))
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: metrics.scaled(4)) {
                        if visibleDestinations.isEmpty {
                            Text("NO MATCHING SECTORS")
                                .font(metrics.font(9, weight: .bold))
                                .foregroundStyle(LCARS.dim)
                        } else {
                            ForEach(visibleDestinations) { folder in
                                Button(folder.filingLabel) {
                                    Task { await store.moveSelected(to: folder) }
                                }
                                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(maxHeight: metrics.scaled(320))
                HStack {
                    Button("ABORT") { store.dialog = .none }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                    Spacer()
                }
            }
            .padding(metrics.scaled(18))
            .frame(maxWidth: metrics.scaled(460))
            .background(LCARS.panel, in: RoundedRectangle(cornerRadius: metrics.scaled(16), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(16), style: .continuous)
                    .stroke(LCARSColors.peach, lineWidth: 2)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onAppear {
            if destinations.isEmpty {
                destinations = store.filingDestinations
            }
        }
    }
}

struct AccountSetupView: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics
    @State private var account: MailAccount
    @State private var password = ""

    init(store: MailStore, account: MailAccount) {
        self.store = store
        _account = State(initialValue: account)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(alignment: .leading, spacing: metrics.scaled(10)) {
                HStack {
                    Text("STATION LINK")
                        .font(metrics.font(14, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(14))
                        .padding(.vertical, metrics.scaled(6))
                        .background(LCARSColors.orange, in: Capsule())
                    Spacer()
                    if !account.isDemo {
                        Button("REMOVE") { store.requestRemoveAccount() }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
                    }
                }

                Text(account.provider.helpNote)
                    .font(metrics.font(9))
                    .foregroundStyle(LCARSColors.peach)
                    .fixedSize(horizontal: false, vertical: true)

                LCARSSegmentControl(
                    label: "CARRIER",
                    options: MailProvider.allCases.filter { $0 != .demo }.map(\.rawValue),
                    selection: account.provider.rawValue,
                    activeColor: LCARSColors.cyan,
                    inactiveColor: LCARSColors.peach
                ) { label in
                    if let provider = MailProvider(rawValue: label) {
                        account.applyProvider(provider)
                    }
                }

                HStack(spacing: metrics.scaled(10)) {
                    LCARSField(title: "DESIGNATION", text: $account.displayName, prompt: "Ops")
                    LCARSField(title: "ADDRESS", text: $account.email, prompt: "ops@domain")
                }
                HStack(spacing: metrics.scaled(10)) {
                    LCARSField(title: "USERNAME", text: $account.username, prompt: "defaults to address")
                    LCARSField(title: "ACCESS CODE", text: $password, secure: true, prompt: "Gmail app password")
                }

                HStack(spacing: metrics.scaled(10)) {
                    LCARSField(title: "IMAP HOST", text: $account.imapHost)
                    LCARSField(title: "IMAP PORT", text: portBinding(\.imapPort))
                    tlsPicker("IMAP TLS", selection: $account.imapTLS)
                }
                HStack(spacing: metrics.scaled(10)) {
                    LCARSField(title: "SMTP HOST", text: $account.smtpHost)
                    LCARSField(title: "SMTP PORT", text: portBinding(\.smtpPort))
                    tlsPicker("SMTP TLS", selection: $account.smtpTLS)
                }

                HStack {
                    Button("ABORT") { store.dialog = .none }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                    Button("PROBE") {
                        Task { await store.saveAccount(account, password: password, testFirst: true) }
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                    Spacer()
                    Button("ENGAGE") {
                        Task { await store.saveAccount(account, password: password, testFirst: false) }
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                }
            }
            .padding(metrics.scaled(18))
            .frame(maxWidth: metrics.scaled(760))
            .background(LCARS.panel, in: RoundedRectangle(cornerRadius: metrics.scaled(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(18), style: .continuous)
                    .stroke(LCARSColors.orange, lineWidth: 2)
            )
        }
    }

    private func tlsPicker(_ title: String, selection: Binding<TLSMode>) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text(title)
                .font(metrics.font(7, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(LCARS.dim)
            Picker(title, selection: selection) {
                ForEach(TLSMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: metrics.scaled(180))
        }
    }

    private func portBinding(_ keyPath: WritableKeyPath<MailAccount, UInt16>) -> Binding<String> {
        Binding(
            get: { String(account[keyPath: keyPath]) },
            set: { account[keyPath: keyPath] = UInt16($0) ?? account[keyPath: keyPath] }
        )
    }
}
