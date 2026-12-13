import Foundation

/// High-frequency engineering / system telemetry, isolated from file-browser navigation state
/// so poll ticks do not invalidate the whole `FileBrowserModel` view graph.
@MainActor
final class EngineeringTelemetryStore: ObservableObject {
    @Published private(set) var engineeringTelemetry: SystemTelemetryReport?
    @Published private(set) var engineeringMetricsHistory = EngineeringMetricsHistory()
    @Published private(set) var networkCacheStats = NetworkMediaCacheStats.empty
    @Published private(set) var networkStagingTelemetry = NetworkStagingTelemetry.idle
    @Published private(set) var pipelineTelemetry = FFmpegPipelineTelemetry.idle
    @Published private(set) var pipelineCapabilities = MediaPipelineCapabilityMatrix(
        videoToolbox: false,
        webmInline: true,
        sevenZipArchive: false,
        quickLook: true,
        finderTrashAPI: false
    )
    @Published private(set) var pipelineTestResult: MediaPipelineTestResult?
    @Published private(set) var trashManifest = TrashManifest.unavailable
    @Published private(set) var sectorAnalysis = SectorAnalysisSnapshot.empty
    @Published private(set) var sectorScanReport: SectorScanReport?
    @Published private(set) var capacityForecast = CapacityForecast.unknownCapacity
    @Published private(set) var isSectorScanning = false
    @Published private(set) var previewMediaTelemetry = PreviewMediaTelemetry.idle

    private var previewCodecSourceURL: URL?
    private var previewProbedVideoCodec: String?
    private var previewProbedAudioCodec: String?

    func setEngineeringTelemetry(_ report: SystemTelemetryReport?) {
        if engineeringTelemetry != report { engineeringTelemetry = report }
    }

    func updateSystemSample(_ system: SystemResourceTelemetry) {
        if var report = engineeringTelemetry {
            report.system = system
            if engineeringTelemetry != report { engineeringTelemetry = report }
        }
    }

    func syncNetworkSectorTelemetry() {
        let stats = NetworkMediaCache.cacheStatistics()
        let staging = NetworkMediaCache.stagingTelemetry
        if networkCacheStats != stats { networkCacheStats = stats }
        if networkStagingTelemetry != staging { networkStagingTelemetry = staging }
    }

    func setPipelineTelemetry(_ snapshot: FFmpegPipelineTelemetry) {
        if pipelineTelemetry != snapshot { pipelineTelemetry = snapshot }
    }

    func setPipelineCapabilities(_ matrix: MediaPipelineCapabilityMatrix) {
        pipelineCapabilities = matrix
    }

    func setPipelineTestResult(_ result: MediaPipelineTestResult?) {
        pipelineTestResult = result
    }

    func setPreviewMediaTelemetry(_ value: PreviewMediaTelemetry) {
        if previewMediaTelemetry != value { previewMediaTelemetry = value }
    }

    func setStorage(
        trash: TrashManifest,
        sector: SectorAnalysisSnapshot,
        forecast: CapacityForecast
    ) {
        trashManifest = trash
        sectorAnalysis = sector
        capacityForecast = forecast
    }

    func setTrashManifest(_ value: TrashManifest) {
        trashManifest = value
    }

    func setSectorAnalysis(_ value: SectorAnalysisSnapshot) {
        sectorAnalysis = value
    }

    func setCapacityForecast(_ value: CapacityForecast) {
        capacityForecast = value
    }

    func setSectorScanning(_ value: Bool) {
        isSectorScanning = value
    }

    func setSectorScanReport(_ value: SectorScanReport?) {
        sectorScanReport = value
    }

    func beginSectorScan() {
        isSectorScanning = true
        sectorScanReport = nil
    }

    func finishSectorScan(_ report: SectorScanReport) {
        sectorScanReport = report
        isSectorScanning = false
    }

    func appendMetricsHistory(from system: SystemResourceTelemetry) {
        let cpu = system.processor.usagePercent
        let ram = system.memory.usedFraction
        let lastCPU = engineeringMetricsHistory.cpuPercent.last
        let lastRAM = engineeringMetricsHistory.ramFraction.last
        let cpuDelta = lastCPU.map { abs($0 - cpu) } ?? 1
        let ramDelta = lastRAM.map { abs($0 - ram) } ?? 1
        guard cpuDelta >= 0.75 || ramDelta >= 0.01 || engineeringMetricsHistory.cpuPercent.isEmpty else {
            return
        }
        var history = engineeringMetricsHistory
        history.append(
            cpu: cpu,
            ram: ram,
            availableBytes: engineeringTelemetry?.currentVolume?.availableBytes
        )
        engineeringMetricsHistory = history
        capacityForecast = history.capacityForecast
    }

    func probedCodecs(for url: URL?) async -> (video: String?, audio: String?) {
        guard let url else {
            previewCodecSourceURL = nil
            previewProbedVideoCodec = nil
            previewProbedAudioCodec = nil
            return (nil, nil)
        }

        if previewCodecSourceURL == url.standardizedFileURL {
            return (previewProbedVideoCodec, previewProbedAudioCodec)
        }

        let probeURL = NetworkMediaCache.cachedURLIfValid(for: url) ?? url
        guard let info = await FFmpegProbe.probe(url: probeURL) else {
            previewCodecSourceURL = url.standardizedFileURL
            previewProbedVideoCodec = nil
            previewProbedAudioCodec = nil
            return (nil, nil)
        }

        previewCodecSourceURL = url.standardizedFileURL
        previewProbedVideoCodec = info.videoCodec?.uppercased()
        previewProbedAudioCodec = info.audioCodec?.uppercased()
        return (previewProbedVideoCodec, previewProbedAudioCodec)
    }
}
