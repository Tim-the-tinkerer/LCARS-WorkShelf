import SwiftUI
import LCARSControls

struct LCARSBatchRenameDialog: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var dialogs: DialogAndContextController
    @Environment(\.lcarsMetrics) private var metrics
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("BATCH RENAME")
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.purple)

            Text("\(browser.selectedEntries.count) SELECTED ITEM(S)")
                .font(metrics.font(9, weight: .semibold))
                .foregroundStyle(LCARS.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, metrics.scaled(14))
                .padding(.top, metrics.scaled(10))

            Picker("MODE", selection: $dialogs.batchRenameRequest.mode) {
                ForEach(BatchRenameMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, metrics.scaled(14))
            .padding(.top, metrics.scaled(8))

            VStack(alignment: .leading, spacing: metrics.scaled(8)) {
                switch dialogs.batchRenameRequest.mode {
                case .findReplace:
                    field("FIND", text: $dialogs.batchRenameRequest.findText)
                    field("REPLACE WITH", text: $dialogs.batchRenameRequest.replaceText)
                case .sequence:
                    field("PREFIX", text: $dialogs.batchRenameRequest.prefix)
                    field("SUFFIX", text: $dialogs.batchRenameRequest.suffix)
                    HStack(spacing: metrics.scaled(8)) {
                        field("START #", text: Binding(
                            get: { String(dialogs.batchRenameRequest.startNumber) },
                            set: { dialogs.batchRenameRequest.startNumber = Int($0) ?? 1 }
                        ))
                        field("PAD DIGITS", text: Binding(
                            get: { String(dialogs.batchRenameRequest.padDigits) },
                            set: { dialogs.batchRenameRequest.padDigits = max(0, Int($0) ?? 0) }
                        ))
                    }
                }
            }
            .padding(metrics.scaled(14))

            HStack {
                Button("CANCEL", action: onCancel)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                Spacer()
                Button("RENAME", action: onConfirm)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple))
                    .disabled(browser.batchRenamePreview.isEmpty)
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.purple, lineWidth: 2)
        )
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text(label)
                .font(metrics.font(8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
            TextField(label, text: text)
                .textFieldStyle(.plain)
                .font(metrics.font(10))
                .foregroundStyle(LCARSColors.peach)
                .padding(.horizontal, metrics.scaled(8))
                .padding(.vertical, metrics.scaled(5))
                .background(Color(white: 0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.scaled(4))
                        .stroke(LCARSColors.purple.opacity(0.6), lineWidth: 1)
                )
        }
    }
}