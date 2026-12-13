import AVFoundation
import AVKit
import AppKit
import SwiftUI
import LCARSControls
import WebKit

extension Notification.Name {
    static let lcarsWebKitHostAttached = Notification.Name("LCARSWebKitHostAttached")
}

struct LCARSVideoPlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.updatesNowPlayingInfoCenter = false
        view.wantsLayer = true
        view.layer?.cornerRadius = 8
        view.layer?.masksToBounds = true
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
        nsView.needsLayout = true
    }
}

struct LCARSWebKitVideoPlayer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WebKitPlayerHostView {
        let host = WebKitPlayerHostView()
        host.attach(webView)
        return host
    }

    func updateNSView(_ nsView: WebKitPlayerHostView, context: Context) {
        nsView.attach(webView)
    }
}

final class WebKitPlayerHostView: NSView {
    private weak var attachedWebView: WKWebView?

    override var isOpaque: Bool { false }

    func attach(_ webView: WKWebView) {
        if attachedWebView === webView, webView.superview === self {
            webView.frame = bounds
            return
        }
        attachedWebView?.removeFromSuperview()
        attachedWebView = webView
        addSubview(webView)
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
    }

    override func layout() {
        super.layout()
        attachedWebView?.frame = bounds
        guard bounds.width > 10, bounds.height > 10, let attachedWebView else { return }
        NotificationCenter.default.post(name: .lcarsWebKitHostAttached, object: attachedWebView)
    }
}

/// Keeps WebKit / AVPlayer surfaces attached while preview is minimized.
struct PinnedMediaPlaybackHost: View {
    @EnvironmentObject private var browser: FileBrowserModel

    var body: some View {
        MediaPlaybackBackendHost(player: browser.audioPlayer)
            .frame(width: 64, height: 64)
            .opacity(0.01)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct MediaPlaybackBackendHost: View {
    @ObservedObject var player: AudioPreviewPlayer

    var body: some View {
        Group {
            if let controller = player.webKitController {
                LCARSWebKitVideoPlayer(webView: controller.webView)
            } else if player.usesAVPlayerVideo, let avPlayer = player.avPlayer {
                LCARSVideoPlayer(player: avPlayer)
            }
        }
    }
}

struct VideoPreviewPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VideoPreviewPanelContent(player: browser.audioPlayer, metrics: metrics)
    }
}

private struct VideoPreviewPanelContent: View {
    @ObservedObject var player: AudioPreviewPlayer
    let metrics: LCARSMetrics

    var body: some View {
        VStack(spacing: metrics.scaled(10)) {
            videoSurface

            if let message = player.loadingMessage {
                VStack(spacing: metrics.scaled(6)) {
                    Text(message)
                        .font(metrics.font(9, weight: .semibold))
                        .foregroundStyle(LCARSColors.blue)
                        .multilineTextAlignment(.center)
                        .monospacedDigit()
                        .padding(.horizontal, metrics.scaled(16))

                    if player.isStagingFromNetwork {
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
            }

            if let error = player.errorMessage {
                Text(error)
                    .font(metrics.font(9, weight: .semibold))
                    .foregroundStyle(LCARSColors.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, metrics.scaled(16))
            }

            statusPill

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
                .disabled(!player.usesInAppTransport)

                Text(AudioPreviewPlayer.formatTime(player.duration))
                    .font(metrics.monoFont(9))
                    .foregroundStyle(LCARS.dim)
                    .frame(width: metrics.scaled(44), alignment: .leading)
            }
            .padding(.horizontal, metrics.scaled(16))

            transportControls
        }
        .padding(.vertical, metrics.scaled(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var videoSurface: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: metrics.scaled(8), style: .continuous)
                .fill(LCARS.panel)

            if player.webKitController != nil || player.usesAVPlayerVideo {
                MediaPlaybackBackendHost(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(8), style: .continuous))
            } else if player.state == .loading {
                VStack(spacing: metrics.scaled(8)) {
                    Text(player.isStagingFromNetwork ? "STAGING NETWORK MEDIA" : "LOADING VIDEO...")
                        .font(metrics.font(10, weight: .bold))
                        .foregroundStyle(LCARSColors.blue)
                    if let message = player.loadingMessage {
                        Text(message)
                            .font(metrics.font(8, weight: .semibold))
                            .foregroundStyle(LCARSColors.cyan)
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, metrics.scaled(12))
                    }
                    if player.isStagingFromNetwork {
                        if let fraction = NetworkMediaCache.stagingTelemetry.progressFraction {
                            ProgressView(value: fraction)
                                .tint(LCARS.alertYellow)
                                .frame(maxWidth: metrics.scaled(220))
                        }
                        Button("CANCEL STAGING") {
                            player.cancelStaging()
                        }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                    }
                }
            } else {
                Text("NO VIDEO SIGNAL")
                    .font(metrics.font(10, weight: .bold))
                    .foregroundStyle(LCARS.dim)
            }

            if let subtitle = player.currentSubtitleText {
                Text(subtitle)
                    .font(metrics.font(11, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(6))
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: metrics.scaled(4)))
                    .padding(.horizontal, metrics.scaled(20))
                    .padding(.bottom, metrics.scaled(12))
                    .transaction { $0.animation = nil }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(8), style: .continuous)
                .stroke(LCARSColors.orange, lineWidth: 2)
        )
        .padding(.horizontal, metrics.scaled(16))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusPill: some View {
        HStack(spacing: metrics.scaled(8)) {
            Circle()
                .fill(statusColor)
                .frame(width: metrics.scaled(8), height: metrics.scaled(8))

            Text(player.statusLabel)
                .font(metrics.font(10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(6))
        .background(statusColor, in: Capsule())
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

    private var canPlay: Bool {
        player.usesInAppTransport && (player.state == .paused || player.state == .stopped)
    }

    private var canPause: Bool {
        player.usesInAppTransport && player.state == .playing
    }

    private var canStop: Bool {
        player.state == .playing || player.state == .paused
    }

    private var transportControls: some View {
        HStack(spacing: metrics.scaled(8)) {
            if player.hasSubtitles {
                Button(player.subtitlesEnabled ? "CC ON" : "CC OFF") {
                    player.toggleSubtitles()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: player.subtitlesEnabled ? LCARSColors.cyan : LCARS.dim))
                .help("Toggle subtitles")

                if player.subtitleTracks.count > 1 {
                    Button("SUBS") { player.cycleSubtitleTrack() }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach))
                        .help("Cycle subtitle track: \(player.selectedSubtitleLabel ?? "")")
                }
            }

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
        .padding(.horizontal, metrics.scaled(16))
    }
}