import LCARSControls
import SwiftUI

struct ComposeView: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { }

            VStack(alignment: .leading, spacing: metrics.scaled(10)) {
                HStack {
                    Text(store.compose?.mode.rawValue ?? "TRANSMIT")
                        .font(metrics.font(14, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(14))
                        .padding(.vertical, metrics.scaled(6))
                        .background(LCARSColors.orange, in: Capsule())
                    Spacer()
                    Text(store.selectedAccount?.email.uppercased() ?? "")
                        .font(metrics.monoFont(9, weight: .semibold))
                        .foregroundStyle(LCARSColors.cyan)
                }

                if let draft = Binding(projected: $store.compose) {
                    HStack(alignment: .bottom, spacing: metrics.scaled(8)) {
                        LCARSField(title: "DESTINATION", text: draft.to, prompt: "name@domain")
                        Button("ROSTER") { store.setPane(.roster) }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.lavender, compact: true))
                            .padding(.bottom, metrics.scaled(4))
                    }
                    if !store.roster.contacts.isEmpty {
                        contactSuggestions(for: draft.to.wrappedValue) { store.appendComposeRecipient($0, field: .to) }
                    }
                    LCARSField(title: "CC", text: draft.cc)
                    LCARSField(title: "BCC", text: draft.bcc)
                    LCARSField(title: "SUBJECT", text: draft.subject)
                    VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                        Text("PAYLOAD")
                            .font(metrics.font(7, weight: .bold))
                            .tracking(0.9)
                            .foregroundStyle(LCARS.dim)
                        TextEditor(text: draft.body)
                            .font(metrics.monoFont(12))
                            .foregroundStyle(LCARSColors.amber)
                            .scrollContentBackground(.hidden)
                            .padding(metrics.scaled(6))
                            .frame(minHeight: metrics.scaled(220))
                            .background(LCARS.display, in: RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                                    .stroke(LCARSColors.orange.opacity(0.45), lineWidth: 1)
                            )
                    }
                }

                HStack {
                    Button("ABORT") { store.cancelCompose() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                    Spacer()
                    Button("ENGAGE") { Task { await store.sendCompose() } }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                        .disabled(store.isBusy)
                }
            }
            .padding(metrics.scaled(18))
            .frame(maxWidth: metrics.scaled(720))
            .background(LCARS.panel, in: RoundedRectangle(cornerRadius: metrics.scaled(18), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(18), style: .continuous)
                    .stroke(LCARSColors.orange, lineWidth: 2)
            )
        }
    }

    private func contactSuggestions(for query: String, pick: @escaping (ContactRecord) -> Void) -> some View {
        let needle = query.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        let matches = store.roster.contacts.filter { contact in
            guard !needle.isEmpty, needle.count >= 1 else { return false }
            return contact.searchBlob.contains(needle)
        }.prefix(6)
        return Group {
            if !matches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: metrics.scaled(4)) {
                        ForEach(Array(matches)) { contact in
                            Button(contact.displayName) { pick(contact) }
                                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                        }
                    }
                }
            }
        }
    }
}

private extension Binding {
    init?(projected: Binding<Value?>) {
        guard let value = projected.wrappedValue else { return nil }
        self.init(
            get: { projected.wrappedValue ?? value },
            set: { projected.wrappedValue = $0 }
        )
    }
}
