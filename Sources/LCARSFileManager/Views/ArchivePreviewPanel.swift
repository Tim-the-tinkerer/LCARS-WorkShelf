import SwiftUI
import LCARSControls

struct ArchivePreviewPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var preview: PreviewContentCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Group {
            if let listing = preview.previewArchiveListing {
                if listing.entries.isEmpty {
                    archiveMessage(
                        title: "ARCHIVE EMPTY OR UNREADABLE",
                        detail: listing.loaderNote ?? "NO ENTRIES FOUND",
                        failed: true
                    )
                } else {
                    archiveListing(listing)
                }
            } else {
                LCARSEmptyStateView(kind: .scanning)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func archiveMessage(title: String, detail: String, failed: Bool) -> some View {
        VStack(spacing: metrics.scaled(10)) {
            Text("◇")
                .font(metrics.font(28, weight: .bold))
                .foregroundStyle(failed ? LCARSColors.red : LCARSColors.amber)
                .opacity(0.65)
            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(failed ? LCARSColors.red : LCARSColors.orange)
            Text(detail)
                .font(metrics.font(9, weight: .semibold))
                .foregroundStyle(LCARS.dim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: metrics.scaled(300))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func archiveListing(_ listing: ArchivePreviewResult) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: metrics.scaled(10)) {
                Text("NAME")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("SIZE")
                    .frame(width: metrics.scaled(72), alignment: .trailing)
                Text("TYPE")
                    .frame(width: metrics.scaled(52), alignment: .trailing)
            }
            .font(metrics.font(7.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(LCARS.dim)
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(6))
            .background(Color(white: 0.08))

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(listing.entries) { entry in
                        archiveRow(entry)
                    }
                }
            }
        }
    }

    private func archiveRow(_ entry: ArchiveEntry) -> some View {
        HStack(spacing: metrics.scaled(10)) {
            Text(entry.path)
                .font(metrics.monoFont(8.5))
                .foregroundStyle(entry.isDirectory ? LCARSColors.cyan : LCARSColors.peach)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(sizeLabel(for: entry))
                .font(metrics.monoFont(8))
                .foregroundStyle(LCARSColors.lavender)
                .frame(width: metrics.scaled(72), alignment: .trailing)

            Text(entry.isDirectory ? "DIR" : "FILE")
                .font(metrics.font(7.5, weight: .bold))
                .foregroundStyle(entry.isDirectory ? LCARSColors.cyan : LCARSColors.amber)
                .frame(width: metrics.scaled(52), alignment: .trailing)
        }
        .padding(.horizontal, metrics.scaled(10))
        .padding(.vertical, metrics.scaled(5))
        .background(Color.white.opacity(0.02))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(LCARS.dim.opacity(0.15))
                .frame(height: 1)
        }
    }

    private func sizeLabel(for entry: ArchiveEntry) -> String {
        guard !entry.isDirectory else { return "—" }
        return ByteCountFormatter.string(fromByteCount: entry.uncompressedSize, countStyle: .file)
    }
}