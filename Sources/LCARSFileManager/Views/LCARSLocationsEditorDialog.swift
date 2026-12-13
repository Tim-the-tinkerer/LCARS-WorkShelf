import SwiftUI
import LCARSControls

struct LCARSLocationsEditorDialog: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var dialogs: DialogAndContextController
    @Environment(\.lcarsMetrics) private var metrics
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("EDIT LOCATIONS")
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.blue)

            Text("CUSTOMIZE SIDEBAR LOCATION BUTTONS")
                .font(metrics.font(8.5, weight: .semibold))
                .foregroundStyle(LCARS.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, metrics.scaled(14))
                .padding(.top, metrics.scaled(10))

            ScrollView {
                VStack(spacing: metrics.scaled(4)) {
                    ForEach(dialogs.locationEditorDrafts) { shortcut in
                        locationRow(shortcut)
                    }
                }
                .padding(.horizontal, metrics.scaled(14))
                .padding(.vertical, metrics.scaled(8))
            }
            .frame(maxHeight: metrics.scaled(220))

            if let selected = dialogs.selectedLocationEditorDraft {
                VStack(alignment: .leading, spacing: metrics.scaled(8)) {
                    field("LABEL", text: binding(for: selected.id, keyPath: \.label))
                    field("PATH", text: binding(for: selected.id, keyPath: \.path), monospaced: true)
                }
                .padding(.horizontal, metrics.scaled(14))
                .padding(.bottom, metrics.scaled(8))
            }

            HStack(spacing: metrics.scaled(6)) {
                Button("ADD") { browser.addLocationEditorEntry() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                Button("HERE") { browser.addLocationEditorEntry(useCurrentDirectory: true) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.lavender))
                    .disabled(browser.isViewingTrash)
                Button("REMOVE") { browser.removeSelectedLocationEditorEntry() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.red))
                    .disabled(dialogs.locationEditorSelectedID == nil)
                Spacer()
                Button("RESET") { browser.resetLocationsEditorToDefaults() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
            }
            .padding(.horizontal, metrics.scaled(14))

            HStack(spacing: metrics.scaled(6)) {
                Button("↑") { browser.moveSelectedLocationEditorEntry(offset: -1) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                    .disabled(!browser.canMoveSelectedLocationEditorEntry(offset: -1))
                Button("↓") { browser.moveSelectedLocationEditorEntry(offset: 1) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                    .disabled(!browser.canMoveSelectedLocationEditorEntry(offset: 1))
                Spacer()
                Button("CANCEL", action: onCancel)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                Button("SAVE", action: onSave)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                    .disabled(dialogs.locationEditorDrafts.isEmpty)
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.vertical, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.blue, lineWidth: 2)
        )
    }

    private func locationRow(_ shortcut: LocationShortcut) -> some View {
        let isSelected = dialogs.locationEditorSelectedID == shortcut.id
        let exists = FileManager.default.fileExists(atPath: shortcut.path)
        return Button {
            dialogs.locationEditorSelectedID = shortcut.id
        } label: {
            HStack(spacing: metrics.scaled(8)) {
                Text(shortcut.label.uppercased())
                    .font(metrics.font(9, weight: .bold))
                    .foregroundStyle(exists ? LCARSColors.peach : LCARS.dim)
                    .frame(width: metrics.scaled(92), alignment: .leading)
                    .lineLimit(1)
                Text(shortcut.path)
                    .font(metrics.monoFont(8))
                    .foregroundStyle(exists ? LCARSColors.lavender : LCARS.dim.opacity(0.7))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, metrics.scaled(8))
            .padding(.vertical, metrics.scaled(6))
            .background(isSelected ? LCARSColors.blue.opacity(0.25) : Color(white: 0.08))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(6))
                    .stroke(isSelected ? LCARSColors.blue : LCARS.dim.opacity(0.25), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func binding(for id: UUID, keyPath: WritableKeyPath<LocationShortcut, String>) -> Binding<String> {
        Binding(
            get: {
                dialogs.locationEditorDrafts.first(where: { $0.id == id })?[keyPath: keyPath] ?? ""
            },
            set: { newValue in
                guard let index = dialogs.locationEditorDrafts.firstIndex(where: { $0.id == id }) else { return }
                dialogs.locationEditorDrafts[index][keyPath: keyPath] = newValue
            }
        )
    }

    private func field(_ label: String, text: Binding<String>, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text(label)
                .font(metrics.font(8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
            TextField(label, text: text)
                .textFieldStyle(.plain)
                .font(monospaced ? metrics.monoFont(10) : metrics.font(10))
                .foregroundStyle(LCARSColors.peach)
                .textCase(nil)
                .padding(.horizontal, metrics.scaled(8))
                .padding(.vertical, metrics.scaled(5))
                .background(Color(white: 0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.scaled(6))
                        .stroke(LCARSColors.blue.opacity(0.6), lineWidth: 1)
                )
        }
    }
}