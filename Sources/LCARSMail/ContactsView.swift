import LCARSControls
import AppKit
import SwiftUI

struct ContactsView: View {
    @ObservedObject var store: MailStore
    @ObservedObject var roster: ContactStore
    @Environment(\.lcarsMetrics) private var metrics
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: metrics.scaled(8)) {
            listPane
                .frame(width: metrics.listWidth)
            editorPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: .lcarsMailAction)) { note in
            if (note.object as? String) == MailAction.focusSearch.rawValue {
                searchFocused = true
            }
        }
    }

    private var listPane: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            HStack(spacing: metrics.scaled(6)) {
                Text("ROSTER")
                    .font(metrics.font(9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.lavender, in: Capsule())

                TextField("SCAN", text: $roster.searchText)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .font(metrics.monoFont(10))
                    .foregroundStyle(LCARSColors.amber)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARS.display, in: Capsule())
                    .overlay(Capsule().stroke(LCARSColors.orange.opacity(0.4), lineWidth: 1))

                Button("NEW") { store.createContact() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange, compact: true))
            }

            if roster.visible.isEmpty {
                Text(roster.searchText.isEmpty ? "NO PERSONNEL ON FILE" : "SCAN RETURNED ZERO")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, metrics.scaled(10))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: metrics.scaled(4)) {
                        ForEach(Array(roster.visible.enumerated()), id: \.element.id) { index, contact in
                            contactRow(contact, color: LCARS.railColor(at: index))
                        }
                    }
                }
            }
        }
        .padding(.top, metrics.scaled(2))
    }

    private func contactRow(_ contact: ContactRecord, color: Color) -> some View {
        let selected = contact.id == roster.selectedID
        return Button {
            roster.select(contact)
        } label: {
            VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                HStack {
                    Text(contact.displayName.uppercased())
                        .font(metrics.font(9, weight: .bold))
                        .foregroundStyle(.black)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(contact.source.rawValue)
                        .font(metrics.font(6.5, weight: .bold))
                        .foregroundStyle(.black.opacity(0.65))
                }
                Text(contactSubtitle(contact))
                    .font(metrics.monoFont(8))
                    .foregroundStyle(.black.opacity(0.7))
                    .lineLimit(1)
            }
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(7))
            .background(
                (selected ? color : color.opacity(0.55)),
                in: RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.35) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Transmit") { store.composeTo(contact) }
            Button("Copy Address") { store.copyContact(contact) }
            Divider()
            Button("Purge", role: .destructive) { store.requestDeleteContact() }
        }
    }

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(8)) {
            if let contact = roster.selected {
                editor(for: contact)
            } else {
                VStack(alignment: .leading, spacing: metrics.scaled(10)) {
                    Text("PERSONNEL ROSTER")
                        .font(metrics.font(18, weight: .bold))
                        .tracking(1.6)
                        .foregroundStyle(LCARSColors.orange)
                    Text("Store destinations locally. Import from macOS Contacts, a vCard, or a CSV file.")
                        .font(metrics.font(11))
                        .foregroundStyle(LCARSColors.peach)
                    Text("NEW creates a blank record. RECEIVE MACOS / VCARD / CSV merge by email.")
                        .font(metrics.font(10))
                        .foregroundStyle(LCARS.dim)
                    Spacer()
                }
                .padding(.top, metrics.scaled(12))
            }
        }
        .padding(metrics.scaled(10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(LCARSColors.lavender.opacity(0.45), lineWidth: metrics.scaled(1.5))
        )
    }

    private func editor(for contact: ContactRecord) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(8)) {
            HStack {
                Text(contact.displayName.uppercased())
                    .font(metrics.font(16, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(LCARSColors.amber)
                Spacer()
                Text(contact.source.rawValue)
                    .font(metrics.font(8, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(3))
                    .background(LCARSColors.lavender, in: Capsule())
            }

            HStack(spacing: metrics.scaled(5)) {
                Button("TRANSMIT") { store.composeTo(contact) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange, compact: true))
                    .disabled(contact.primaryEmail.isEmpty)
                Button("COPY") { store.copyContact(contact) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue, compact: true))
                Button("VCARD") { store.exportSelectedContact() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan, compact: true))
                Button("PURGE") { store.requestDeleteContact() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
            }

            field("DESIGNATION", contact.name) { name in
                store.updateContact { $0.name = name }
            }
            field("NICKNAME", contact.nickname) { nickname in
                store.updateContact { $0.nickname = nickname }
            }
            field("ORGANIZATION", contact.organization) { organization in
                store.updateContact { $0.organization = organization }
            }
            field("TITLE", contact.jobTitle) { title in
                store.updateContact { $0.jobTitle = title }
            }
            field("DEPARTMENT", contact.department) { department in
                store.updateContact { $0.department = department }
            }
            field("EMAIL", contact.emails.joined(separator: ", ")) { value in
                store.updateContact {
                    $0.emails = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                }
            }
            field("PHONE", contact.phones.joined(separator: ", ")) { value in
                store.updateContact {
                    $0.phones = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                }
            }
            field("LOCATION", contact.postalAddresses.joined(separator: " | ")) { value in
                store.updateContact {
                    $0.postalAddresses = value.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                }
            }
            field("URL", contact.urls.joined(separator: ", ")) { value in
                store.updateContact {
                    $0.urls = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                }
            }

            VStack(alignment: .leading, spacing: metrics.scaled(3)) {
                Text("NOTES")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(LCARS.dim)
                TextEditor(text: notesBinding(contact))
                    .font(metrics.monoFont(12))
                    .foregroundStyle(LCARSColors.amber)
                    .scrollContentBackground(.hidden)
                    .padding(metrics.scaled(6))
                    .frame(minHeight: metrics.scaled(140))
                    .background(LCARS.well, in: RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                            .stroke(LCARSColors.orange.opacity(0.45), lineWidth: 1)
                    )
            }
        }
    }

    private func contactSubtitle(_ contact: ContactRecord) -> String {
        let parts = [
            contact.primaryEmail,
            contact.phones.first ?? "",
            contact.jobTitle,
            contact.organization,
        ].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "NO ADDRESS" : parts.joined(separator: "  ·  ")
    }

    private func field(_ title: String, _ value: String, onChange: @escaping (String) -> Void) -> some View {
        LCARSField(title: title, text: Binding(
            get: { value },
            set: onChange
        ))
    }

    private func notesBinding(_ contact: ContactRecord) -> Binding<String> {
        Binding(
            get: { contact.notes },
            set: { notes in store.updateContact { $0.notes = notes } }
        )
    }
}
