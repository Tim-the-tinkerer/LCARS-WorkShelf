import Foundation
import SwiftUI
import LCARSControls

enum MovePickerDirectoryLoader {
    static func entries(at url: URL) -> [FileEntry] {
        let fileManager = FileManager.default
        do {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return []
            }

            let urls = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )

            return try urls.map { child -> FileEntry in
                let values = try child.resourceValues(forKeys: [
                    .isDirectoryKey, .fileSizeKey, .contentModificationDateKey,
                ])
                return FileEntry(
                    url: child,
                    name: child.lastPathComponent,
                    isDirectory: values.isDirectory ?? false,
                    size: values.isDirectory == true ? nil : Int64(values.fileSize ?? 0),
                    modified: values.contentModificationDate ?? .distantPast
                )
            }
        } catch {
            return []
        }
    }
}

struct LCARSMoveToDialog: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var transfers: TransferAndUndoCoordinator
    @EnvironmentObject private var dialogs: DialogAndContextController
    @Environment(\.lcarsMetrics) private var metrics
    let containerSize: CGSize

    private var dialogWidth: CGFloat {
        min(max(metrics.scaled(500), containerSize.width * 0.72), metrics.scaled(560))
    }

    private var dialogMaxHeight: CGFloat {
        min(containerSize.height * 0.88, metrics.scaled(580))
    }

    private var listScrollHeight: CGFloat {
        max(metrics.scaled(140), dialogMaxHeight - metrics.scaled(250))
    }

    private var folders: [FileEntry] {
        transfers.movePickerDisplayedEntries
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            VStack(alignment: .leading, spacing: metrics.scaled(8)) {
                Text("DESTINATION")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(LCARS.dim)
                    .textCase(.uppercase)

                Text(transfers.movePickerPathDisplay)
                    .font(metrics.monoFont(9))
                    .foregroundStyle(LCARSColors.peach)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: metrics.scaled(6)) {
                    Button("PARENT") { browser.movePickerGoUp() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                        .disabled(!transfers.movePickerCanGoUp(rootURL: browser.rootURL))

                    TextField("FILTER...", text: Binding(
                        get: { transfers.movePickerFilterText },
                        set: { transfers.movePickerFilterText = $0 }
                    ))
                        .textFieldStyle(.plain)
                        .font(metrics.font(9))
                        .foregroundStyle(LCARSColors.orange)
                        .padding(.horizontal, metrics.scaled(8))
                        .padding(.vertical, metrics.scaled(4))
                        .frame(maxWidth: .infinity)
                        .background(Color(white: 0.08))
                        .overlay(Capsule().stroke(LCARSColors.orange, lineWidth: 1.5))
                }

                folderList
            }
            .padding(metrics.scaled(12))

            shortcutBar
                .padding(.horizontal, metrics.scaled(12))
                .padding(.bottom, metrics.scaled(8))

            footer
        }
        .frame(width: dialogWidth)
        .frame(maxHeight: dialogMaxHeight)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.cyan, lineWidth: 2)
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text("MOVE TO")
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .textCase(.uppercase)
            Text(transfers.movePickerSourceName)
                .font(metrics.font(9, weight: .semibold))
                .foregroundStyle(LCARS.dim)
                .lineLimit(1)
                .truncationMode(.middle)
                .textCase(.uppercase)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(metrics.scaled(12))
        .background(LCARSColors.cyan)
    }

    private var folderList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("FOLDER")
                Spacer()
                Text("\(folders.count)")
                    .foregroundStyle(LCARS.dim)
            }
            .font(metrics.font(8, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.black)
            .textCase(.uppercase)
            .padding(.horizontal, metrics.scaled(10))
            .frame(height: metrics.rowHeight)
            .background(LCARSColors.amber)

            Group {
                if folders.isEmpty {
                    Text(transfers.movePickerFilterText.isEmpty
                         ? "NO FOLDERS IN THIS LOCATION"
                         : "NO MATCHING FOLDERS")
                        .font(metrics.font(9, weight: .semibold))
                        .foregroundStyle(LCARS.dim)
                        .multilineTextAlignment(.center)
                        .textCase(.uppercase)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(metrics.scaled(12))
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 0) {
                            ForEach(folders) { entry in
                                Button {
                                    browser.navigateMovePicker(into: entry)
                                } label: {
                                    HStack(spacing: metrics.scaled(6)) {
                                        Text("◆")
                                            .font(metrics.font(9))
                                            .frame(width: metrics.iconColumnWidth)
                                            .foregroundStyle(LCARSColors.amber)
                                        Text(entry.name)
                                            .font(metrics.font(10, weight: .bold))
                                            .foregroundStyle(LCARSColors.amber)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .textCase(.uppercase)
                                    }
                                    .padding(.horizontal, metrics.scaled(10))
                                    .frame(height: metrics.rowHeight)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Rectangle()
                                    .fill(Color.white.opacity(0.05))
                                    .frame(height: 1)
                            }
                        }
                    }
                }
            }
            .frame(height: listScrollHeight)
            .background(Color(white: 0.06))
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(10)))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(10))
                .stroke(LCARSColors.orange.opacity(0.6), lineWidth: 1.5)
        )
    }

    private var shortcutBar: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            Text("QUICK LOCATIONS — SCROLL →")
                .font(metrics.font(7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
                .textCase(.uppercase)

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: metrics.scaled(5)) {
                    ForEach(Array(dialogs.locationShortcuts.enumerated()), id: \.element.id) { index, shortcut in
                        Button(shortcut.label) {
                            browser.loadMovePicker(at: shortcut.url)
                        }
                        .buttonStyle(LCARSShortcutPillStyle(
                            color: LCARS.sidebarColors[index % LCARS.sidebarColors.count]
                        ))
                    }
                }
                .padding(.vertical, metrics.scaled(2))
            }
            .frame(maxWidth: .infinity)
            .frame(height: metrics.scaled(34))
            .clipped()
        }
    }

    private var footer: some View {
        HStack(spacing: metrics.scaled(8)) {
            if !browser.canMoveToPickerLocation {
                Text("INVALID DESTINATION")
                    .font(metrics.font(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.red)
                    .textCase(.uppercase)
            }

            Spacer()

            Button("CANCEL") { browser.cancelDialog() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))

            Button("MOVE HERE") { browser.confirmMoveToDestination() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                .disabled(!browser.canMoveToPickerLocation)
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(12))
    }
}