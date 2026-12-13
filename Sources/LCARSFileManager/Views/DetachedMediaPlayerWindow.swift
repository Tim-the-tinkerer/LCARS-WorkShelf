import SwiftUI
import LCARSControls

enum LCARSMediaPlayerWindowID {
    static let value = "lcars-media-player"
}

/// Standalone LCARS media player window — shares playback state with the main browser.
struct DetachedMediaPlayerView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var media: MediaSessionStore
    @EnvironmentObject private var preview: PreviewContentCoordinator

    private var accent: Color {
        media.previewVideoURL != nil ? LCARSColors.orange : LCARSColors.lavender
    }

    var body: some View {
        GeometryReader { geometry in
            let metrics = media.detachedPlayerMiniMode
                ? LCARSMetrics.detachedPlayerMini(size: geometry.size)
                : LCARSMetrics.detachedPlayer(size: geometry.size)

            Group {
                if media.detachedPlayerMiniMode {
                    detachedMiniContent(metrics: metrics)
                } else {
                    detachedFullContent(metrics: metrics)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsDetachedPlayer, true)
        }
        .frame(
            minWidth: media.detachedPlayerMiniMode ? 400 : 400,
            minHeight: media.detachedPlayerMiniMode ? 48 : 460
        )
        .background(media.detachedPlayerMiniMode ? Color.clear : LCARS.black)
        .onAppear {
            MediaPlayerWindowController.applyLayout(mini: media.detachedPlayerMiniMode)
        }
        .onDisappear {
            if media.mediaPlayerDetached {
                browser.attachMediaPlayer()
            }
        }
    }

    @ViewBuilder
    private func detachedMiniContent(metrics: LCARSMetrics) -> some View {
        MediaPlayerMiniControls(
            player: media.audioPlayer,
            title: preview.previewTitle,
            isVideo: media.previewVideoURL != nil,
            isMediaQueueActive: media.isMediaQueueActive,
            mediaQueuePositionLabel: media.mediaQueuePositionLabel,
            canNavigateMediaQueue: { browser.canNavigateMediaQueue(offset: $0) },
            onAdvanceQueue: { browser.advanceMediaQueue(offset: $0) },
            metrics: metrics,
            trailingActions: .detached(
                onFull: { browser.setDetachedPlayerMiniMode(false) },
                onDock: {
                    browser.attachMediaPlayer()
                    MediaPlayerWindowController.closeDetachedPlayer()
                },
                onClose: {
                    browser.closePreview()
                    MediaPlayerWindowController.closeDetachedPlayer()
                }
            )
        )
        .padding(.horizontal, metrics.scaled(6))
        .padding(.vertical, metrics.scaled(4))
        .background { mediaPlaybackHost }
    }

    @ViewBuilder
    private func detachedFullContent(metrics: LCARSMetrics) -> some View {
        VStack(spacing: 0) {
            header(metrics: metrics)

            if !preview.previewNote.isEmpty {
                Text(preview.previewNote)
                    .font(metrics.font(9, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(LCARSColors.amber)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, metrics.scaled(14))
                    .padding(.vertical, metrics.scaled(6))
                    .background(Color(red: 0.12, green: 0.08, blue: 0.02))
            }

            Group {
                if media.previewVideoURL != nil {
                    VideoPreviewPanel()
                } else if media.previewAudioURL != nil {
                    AudioPreviewPanel()
                } else {
                    Text("NO ACTIVE MEDIA")
                        .font(metrics.font(11, weight: .bold))
                        .foregroundStyle(LCARS.dim)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .textCase(.uppercase)
        .background { windowIdentifier }
        .background { mediaPlaybackHost }
    }

    private var windowIdentifier: some View {
        MediaPlayerWindowIdentifier(id: LCARSMediaPlayerWindowID.value)
    }

    @ViewBuilder
    private var mediaPlaybackHost: some View {
        if browser.needsDetachedMediaPlaybackHost {
            PinnedMediaPlaybackHost()
                .frame(width: 64, height: 64)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        if media.isMediaQueueActive {
            MediaQueueInputHandler()
        }
    }

    private func header(metrics: LCARSMetrics) -> some View {
        HStack(spacing: metrics.scaled(10)) {
            Text(preview.previewTitle)
                .font(metrics.font(11, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            if media.isMediaQueueActive {
                Text(media.mediaQueuePositionLabel)
                    .font(metrics.font(9, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.amber, in: Capsule())
            }

            Button("MINI") {
                browser.setDetachedPlayerMiniMode(true)
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
            .help("Compact mini player window")

            Button("DOCK") {
                browser.attachMediaPlayer()
                MediaPlayerWindowController.closeDetachedPlayer()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
            .help("Return player to main window mini player")

            Button("CLOSE") {
                browser.closePreview()
                MediaPlayerWindowController.closeDetachedPlayer()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.purple))
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(10))
        .background(accent)
    }
}