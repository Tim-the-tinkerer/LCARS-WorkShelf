import SwiftUI
import LCARSControls

/// Compact floating mini player shown while audio/video preview is minimized.
struct MiniMediaPlayer: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var media: MediaSessionStore
    @EnvironmentObject private var preview: PreviewContentCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        MediaPlayerMiniControls(
            player: media.audioPlayer,
            title: preview.previewTitle,
            isVideo: media.previewVideoURL != nil,
            isMediaQueueActive: media.isMediaQueueActive,
            mediaQueuePositionLabel: media.mediaQueuePositionLabel,
            canNavigateMediaQueue: { browser.canNavigateMediaQueue(offset: $0) },
            onAdvanceQueue: { browser.advanceMediaQueue(offset: $0) },
            metrics: metrics,
            trailingActions: .docked(
                onExpand: { browser.expandPreview() },
                onDetach: { browser.detachMediaPlayer() },
                onClose: { browser.closePreview() }
            )
        )
        .shadow(color: (media.previewVideoURL != nil ? LCARSColors.orange : LCARSColors.lavender).opacity(0.2),
                radius: metrics.scaled(4),
                y: metrics.scaled(2))
    }
}

enum MediaPlayerMiniTrailingActions {
    case docked(onExpand: () -> Void, onDetach: () -> Void, onClose: () -> Void)
    case detached(onFull: () -> Void, onDock: () -> Void, onClose: () -> Void)
}

struct MediaPlayerMiniControls: View {
    @ObservedObject var player: AudioPreviewPlayer
    let title: String
    let isVideo: Bool
    let isMediaQueueActive: Bool
    let mediaQueuePositionLabel: String
    let canNavigateMediaQueue: (Int) -> Bool
    let onAdvanceQueue: (Int) -> Void
    let metrics: LCARSMetrics
    let trailingActions: MediaPlayerMiniTrailingActions

    private var accent: Color { isVideo ? LCARSColors.orange : LCARSColors.lavender }

    var body: some View {
        HStack(spacing: metrics.scaled(5)) {
            Circle()
                .fill(statusColor)
                .frame(width: metrics.scaled(6), height: metrics.scaled(6))

            Text(title)
                .font(metrics.font(8, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(.black)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: metrics.scaled(88), alignment: .leading)

            if isMediaQueueActive {
                Text(mediaQueuePositionLabel)
                    .font(metrics.font(7, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(5))
                    .padding(.vertical, metrics.scaled(2))
                    .background(LCARSColors.amber, in: Capsule())

                Button("◀") { onAdvanceQueue(-1) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                    .disabled(!canNavigateMediaQueue(-1))

                Button("▶") { onAdvanceQueue(1) }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                    .disabled(!canNavigateMediaQueue(1))
            }

            Text(AudioPreviewPlayer.formatTime(player.currentTime))
                .font(metrics.monoFont(7))
                .foregroundStyle(LCARSColors.peach)
                .frame(width: metrics.scaled(32), alignment: .trailing)

            Slider(
                value: Binding(
                    get: { player.currentTime },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 1)
            )
            .tint(accent)
            .controlSize(.mini)
            .frame(width: metrics.scaled(72))
            .disabled(!player.usesInAppTransport)

            Text(AudioPreviewPlayer.formatTime(player.duration))
                .font(metrics.monoFont(7))
                .foregroundStyle(LCARS.dim)
                .frame(width: metrics.scaled(32), alignment: .leading)

            Button(player.isPlaying ? "⏸" : "▶") {
                player.togglePlayback()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
            .disabled(player.state == .loading || player.state == .failed)

            Button("⏹") { player.stopPlayback() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.red))
                .disabled(player.state != .playing && player.state != .paused)

            trailingButtons
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(4))
        .background(accent, in: Capsule())
        .textCase(.uppercase)
    }

    @ViewBuilder
    private var trailingButtons: some View {
        switch trailingActions {
        case .docked(let onExpand, let onDetach, let onClose):
            Button("↗") { onExpand() }
                .buttonStyle(LCARSToolbarButtonStyle(color: accent))
                .help("Expand preview in main window")

            Button("OUT") { onDetach() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Detach to separate window")

            Button("×") { onClose() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple))

        case .detached(let onFull, let onDock, let onClose):
            Button("FULL") { onFull() }
                .buttonStyle(LCARSToolbarButtonStyle(color: accent))
                .help("Expand detached player")

            Button("DOCK") { onDock() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Return to main window mini player")

            Button("×") { onClose() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple))
        }
    }

    private var statusColor: Color {
        switch player.state {
        case .loading: LCARSColors.blue
        case .playing: LCARSColors.orange
        case .paused: LCARSColors.amber
        case .stopped: LCARS.dim
        case .failed: LCARSColors.red
        }
    }
}