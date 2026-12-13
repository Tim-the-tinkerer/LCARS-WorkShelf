import AppKit
import SwiftUI
import LCARSControls

struct AudioPreviewPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        AudioPreviewPanelContent(player: browser.audioPlayer, metrics: metrics)
    }
}

private struct AudioPreviewPanelContent: View {
    @ObservedObject var player: AudioPreviewPlayer
    let metrics: LCARSMetrics

    var body: some View {
        ZStack {
            // Inline WebKit audio (ogg/opus/wma/weba) is played by a WKWebView. WebKit only
            // starts a media element once its view is attached to the window at a real
            // (>10x10) size, so the audio panel must host that view. An <audio> element paints
            // nothing, so the view is naturally invisible over the LCARS background; we avoid
            // near-zero opacity here because WebKit throttles/suspends media in hidden views.
            if player.webKitController != nil {
                MediaPlaybackBackendHost(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            audioControls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var audioControls: some View {
        VStack(spacing: metrics.scaled(14)) {
            Spacer(minLength: 0)

            if let artwork = player.artwork {
                AudioArtworkView(image: artwork, metrics: metrics)
                    .padding(.horizontal, metrics.scaled(20))
            } else {
                AudioArtworkPlaceholder(status: player.artworkStatus, metrics: metrics)
                    .padding(.horizontal, metrics.scaled(20))
            }

            statusPill

            if let error = player.errorMessage {
                Text(error)
                    .font(metrics.font(9, weight: .semibold))
                    .foregroundStyle(LCARSColors.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, metrics.scaled(20))
            }

            if player.isStagingFromNetwork {
                VStack(spacing: metrics.scaled(6)) {
                    if let message = player.loadingMessage {
                        Text(message)
                            .font(metrics.font(9, weight: .semibold))
                            .foregroundStyle(LCARSColors.cyan)
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, metrics.scaled(16))
                    }
                    if let fraction = NetworkMediaCache.stagingTelemetry.progressFraction {
                        ProgressView(value: fraction)
                            .tint(LCARS.alertYellow)
                            .padding(.horizontal, metrics.scaled(40))
                    }
                    Button("CANCEL STAGING") {
                        player.cancelStaging()
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                }
            }

            AudioWaveformView(isActive: player.isPlaying, state: player.state, metrics: metrics)
                .frame(height: metrics.scaled(64))
                .padding(.horizontal, metrics.scaled(20))

            HStack(spacing: metrics.scaled(10)) {
                Text(AudioPreviewPlayer.formatTime(player.currentTime))
                    .font(metrics.monoFont(9))
                    .foregroundStyle(LCARSColors.peach)
                    .frame(width: metrics.scaled(44), alignment: .trailing)

                Slider(
                    value: Binding(
                        get: { player.currentTime },
                        set: { player.seek(to: $0) }
                    ),
                    in: 0...max(player.duration, 1)
                )
                .tint(LCARSColors.orange)
                .disabled(player.state == .loading || player.state == .failed)

                Text(AudioPreviewPlayer.formatTime(player.duration))
                    .font(metrics.monoFont(9))
                    .foregroundStyle(LCARS.dim)
                    .frame(width: metrics.scaled(44), alignment: .leading)
            }
            .padding(.horizontal, metrics.scaled(20))

            transportControls

            Spacer(minLength: 0)
        }
        .padding(.vertical, metrics.scaled(16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusPill: some View {
        HStack(spacing: metrics.scaled(8)) {
            ZStack {
                if player.isPlaying {
                    Circle()
                        .fill(statusColor.opacity(0.35))
                        .frame(width: metrics.scaled(16), height: metrics.scaled(16))
                        .scaleEffect(player.isPlaying ? 1.35 : 1.0)
                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: player.isPlaying)
                }

                Circle()
                    .fill(statusColor)
                    .frame(width: metrics.scaled(8), height: metrics.scaled(8))
            }

            Text(player.statusLabel)
                .font(metrics.font(10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(6))
        .background(statusColor, in: Capsule())
    }

    private var canPlay: Bool {
        player.state == .paused || player.state == .stopped
    }

    private var canPause: Bool {
        player.state == .playing
    }

    private var canStop: Bool {
        player.state == .playing || player.state == .paused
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

    private var transportControls: some View {
        HStack(spacing: metrics.scaled(8)) {
            Button("PLAY") { player.play() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                .disabled(!canPlay)
                .opacity(canPlay ? 1 : 0.45)

            Button("PAUSE") { player.pause() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                .disabled(!canPause)
                .opacity(canPause ? 1 : 0.45)

            Button("STOP") { player.stopPlayback() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.red))
                .disabled(!canStop)
                .opacity(canStop ? 1 : 0.45)
        }
        .padding(.horizontal, metrics.scaled(20))
    }
}

// MARK: - Album artwork

private struct AudioArtworkPlaceholder: View {
    let status: String
    let metrics: LCARSMetrics

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                .fill(LCARS.panel.opacity(0.5))
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                        .stroke(LCARS.dim.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                )

            VStack(spacing: metrics.scaled(8)) {
                Image(systemName: "music.note")
                    .font(.system(size: metrics.scaled(40), weight: .light))
                    .foregroundStyle(LCARS.dim)
                Text(status.isEmpty ? "AUDIO" : status)
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(LCARS.dim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, metrics.scaled(12))
            }
        }
        .frame(width: metrics.scaled(220), height: metrics.scaled(220))
    }
}

private struct AudioArtworkView: View {
    let image: NSImage
    let metrics: LCARSMetrics

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(maxWidth: metrics.scaled(220), maxHeight: metrics.scaled(220))
            .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                    .stroke(LCARSColors.orange, lineWidth: 2)
            )
            .shadow(color: LCARSColors.orange.opacity(0.25), radius: metrics.scaled(8), y: metrics.scaled(2))
            .accessibilityLabel("Album artwork")
    }
}

// MARK: - Animated waveform

private struct AudioWaveformView: View {
    let isActive: Bool
    let state: AudioPlaybackState
    let metrics: LCARSMetrics

    private let barCount = 24

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isActive)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate

            HStack(alignment: .center, spacing: metrics.scaled(3)) {
                ForEach(0..<barCount, id: \.self) { index in
                    waveformBar(index: index, phase: phase)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func waveformBar(index: Int, phase: TimeInterval) -> some View {
        let height = barHeight(index: index, phase: phase)

        return Capsule()
            .fill(barColor)
            .frame(width: metrics.scaled(5), height: height)
    }

    private func barHeight(index: Int, phase: TimeInterval) -> CGFloat {
        let base = metrics.scaled(6)
        switch state {
        case .loading:
            return metrics.scaled(10 + CGFloat(index % 3) * 3)
        case .failed, .stopped:
            return base
        case .paused:
            return metrics.scaled(14 + CGFloat(index % 5) * 2)
        case .playing:
            let seed = Double(index) * 0.55
            let wave = abs(sin(phase * 3.2 + seed)) * 0.65 + abs(cos(phase * 2.1 + seed * 1.3)) * 0.35
            return metrics.scaled(12 + wave * 48)
        }
    }

    private var barColor: Color {
        switch state {
        case .loading: LCARSColors.blue.opacity(0.6)
        case .playing: LCARSColors.orange
        case .paused: LCARSColors.amber
        case .stopped: LCARS.dim.opacity(0.5)
        case .failed: LCARSColors.red.opacity(0.5)
        }
    }
}

struct AudioToolbarStatus: View {
    @ObservedObject var player: AudioPreviewPlayer
    let metrics: LCARSMetrics

    private var toolbarStatusColor: Color {
        switch player.state {
        case .loading: LCARSColors.blue
        case .playing: LCARSColors.orange
        case .paused: LCARSColors.amber
        case .failed: LCARSColors.red
        case .stopped: LCARS.dim
        }
    }

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Circle()
                .fill(toolbarStatusColor)
                .frame(width: metrics.scaled(7), height: metrics.scaled(7))

            Text(player.statusLabel)
                .font(metrics.font(8, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(8))
                .padding(.vertical, metrics.scaled(3))
                .background(toolbarStatusColor, in: Capsule())

            Button("STOP") { player.stopPlayback() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.red))
                .disabled(player.state != .playing && player.state != .paused)
        }
    }
}