import LCARSChronometry
import Foundation
import SwiftUI

// MARK: - Compatibility accessors for isolated high-frequency stores
//
// Views that must refresh on telemetry/media/chronometer ticks should observe
// `telemetry`, `media`, or `chronometer` via `@EnvironmentObject`, not these
// shims on `FileBrowserModel` (which intentionally do not re-publish).
// Domain coordinators (navigation / transfers / preview / interfaceSettings /
// detachedWindows) do not forward through the façade — views observe them
// directly via `@EnvironmentObject`.

extension View {
    /// Inject browser + isolated high-frequency stores so tick-heavy panels
    /// can subscribe without invalidating the whole file-browser graph.
    func lcarsBrowserEnvironment(_ browser: FileBrowserModel) -> some View {
        self
            .environmentObject(browser)
            .environmentObject(browser.telemetry)
            .environmentObject(browser.media)
            .environmentObject(browser.chronometer)
            .environmentObject(browser.navigation)
            .environmentObject(browser.transfers)
            .environmentObject(browser.preview)
            .environmentObject(browser.interfaceSettings)
            .environmentObject(browser.detachedWindows)
            .environmentObject(browser.dialogs)
            .environmentObject(browser.collections)
    }
}

extension FileBrowserModel {
    // Engineering telemetry
    var engineeringTelemetry: SystemTelemetryReport? {
        get { telemetry.engineeringTelemetry }
        set { telemetry.setEngineeringTelemetry(newValue) }
    }

    var engineeringMetricsHistory: EngineeringMetricsHistory {
        telemetry.engineeringMetricsHistory
    }

    var networkCacheStats: NetworkMediaCacheStats {
        telemetry.networkCacheStats
    }

    var networkStagingTelemetry: NetworkStagingTelemetry {
        telemetry.networkStagingTelemetry
    }

    var pipelineTelemetry: FFmpegPipelineTelemetry {
        get { telemetry.pipelineTelemetry }
        set { telemetry.setPipelineTelemetry(newValue) }
    }

    var pipelineCapabilities: MediaPipelineCapabilityMatrix {
        get { telemetry.pipelineCapabilities }
        set { telemetry.setPipelineCapabilities(newValue) }
    }

    var pipelineTestResult: MediaPipelineTestResult? {
        get { telemetry.pipelineTestResult }
        set { telemetry.setPipelineTestResult(newValue) }
    }

    var trashManifest: TrashManifest {
        get { telemetry.trashManifest }
        set { telemetry.setTrashManifest(newValue) }
    }

    var sectorAnalysis: SectorAnalysisSnapshot {
        get { telemetry.sectorAnalysis }
        set { telemetry.setSectorAnalysis(newValue) }
    }

    var sectorScanReport: SectorScanReport? {
        get { telemetry.sectorScanReport }
        set { telemetry.setSectorScanReport(newValue) }
    }

    var capacityForecast: CapacityForecast {
        get { telemetry.capacityForecast }
        set { telemetry.setCapacityForecast(newValue) }
    }

    var isSectorScanning: Bool {
        get { telemetry.isSectorScanning }
        set { telemetry.setSectorScanning(newValue) }
    }

    var previewMediaTelemetry: PreviewMediaTelemetry {
        get { telemetry.previewMediaTelemetry }
        set { telemetry.setPreviewMediaTelemetry(newValue) }
    }

    // Media session
    var audioPlayer: AudioPreviewPlayer { media.audioPlayer }

    var previewMinimized: Bool {
        get { media.previewMinimized }
        set { media.setPreviewMinimized(newValue) }
    }

    var mediaPlayerDetached: Bool {
        get { media.mediaPlayerDetached }
        set { media.mediaPlayerDetached = newValue }
    }

    var detachedPlayerMiniMode: Bool {
        get { media.detachedPlayerMiniMode }
        set { media.setDetachedMiniMode(newValue) }
    }

    var mediaPlayerDetachToken: Int {
        get { media.mediaPlayerDetachToken }
        set { media.mediaPlayerDetachToken = newValue }
    }

    var previewAudioURL: URL? {
        get { media.previewAudioURL }
        set { media.setPreviewAudioURL(newValue) }
    }

    var previewVideoURL: URL? {
        get { media.previewVideoURL }
        set { media.setPreviewVideoURL(newValue) }
    }

    var mediaQueueEntries: [FileEntry] {
        get { media.mediaQueueEntries }
        set {
            media.setQueue(
                entries: newValue,
                index: media.mediaQueueIndex,
                order: media.mediaQueuePlaybackOrder,
                position: media.mediaQueuePlaybackPosition,
                scope: media.mediaQueueScope
            )
        }
    }

    var mediaQueueIndex: Int? {
        get { media.mediaQueueIndex }
        set {
            media.setQueue(
                entries: media.mediaQueueEntries,
                index: newValue,
                order: media.mediaQueuePlaybackOrder,
                position: media.mediaQueuePlaybackPosition,
                scope: media.mediaQueueScope
            )
        }
    }

    var mediaQueuePlaybackOrder: [Int] {
        get { media.mediaQueuePlaybackOrder }
        set {
            media.setQueue(
                entries: media.mediaQueueEntries,
                index: media.mediaQueueIndex,
                order: newValue,
                position: media.mediaQueuePlaybackPosition,
                scope: media.mediaQueueScope
            )
        }
    }

    var mediaQueuePlaybackPosition: Int {
        get { media.mediaQueuePlaybackPosition }
        set {
            media.setQueue(
                entries: media.mediaQueueEntries,
                index: media.mediaQueueIndex,
                order: media.mediaQueuePlaybackOrder,
                position: newValue,
                scope: media.mediaQueueScope
            )
        }
    }

    var mediaQueueScope: MediaQueueScope {
        get { media.mediaQueueScope }
        set {
            media.setQueue(
                entries: media.mediaQueueEntries,
                index: media.mediaQueueIndex,
                order: media.mediaQueuePlaybackOrder,
                position: media.mediaQueuePlaybackPosition,
                scope: newValue
            )
        }
    }

    var mediaQueueAutoAdvance: Bool {
        get { media.mediaQueueAutoAdvance }
        set { media.setAutoAdvance(newValue) }
    }

    var mediaQueueShuffleEnabled: Bool {
        get { media.mediaQueueShuffleEnabled }
        set { media.setShuffleEnabled(newValue) }
    }

    var mediaQueueRepeatMode: MediaQueueRepeatMode {
        get { media.mediaQueueRepeatMode }
        set { media.setRepeatMode(newValue) }
    }

    // Chronometer
    var stardate: String { chronometer.stardate }

    var stardateMode: StardateMode {
        get { chronometer.stardateMode }
        set { chronometer.setMode(newValue) }
    }

    var stardateUseUTC: Bool {
        get { chronometer.stardateUseUTC }
        set { chronometer.setUseUTC(newValue) }
    }
}
