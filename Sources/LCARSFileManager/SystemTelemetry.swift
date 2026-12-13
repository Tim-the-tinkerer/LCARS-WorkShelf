import Foundation

struct VolumeTelemetry: Identifiable, Equatable {
    let id: String
    let name: String
    let path: String
    let totalBytes: Int64?
    let availableBytes: Int64?
    let sectorKind: String
    let connectionLabel: String
    let isNetworkVolume: Bool

    var usedFraction: Double? {
        guard let totalBytes, let availableBytes, totalBytes > 0 else { return nil }
        let used = max(0, totalBytes - availableBytes)
        return Double(used) / Double(totalBytes)
    }

    var usedLabel: String {
        guard let fraction = usedFraction else { return "—" }
        return String(format: "%.0f%% USED", fraction * 100)
    }

    var capacityLabel: String {
        guard let totalBytes, let availableBytes else { return "CAPACITY UNKNOWN" }
        let used = max(0, totalBytes - availableBytes)
        return "\(ByteCountFormatter.string(fromByteCount: used, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))"
    }
}

struct FFmpegTelemetry: Equatable {
    let isAvailable: Bool
    let ffmpegPath: String?
    let ffprobePath: String?
    let hardwareH264: Bool
    let statusLabel: String
}

struct SystemTelemetryReport: Equatable {
    var currentVolume: VolumeTelemetry?
    var mountedVolumes: [VolumeTelemetry]
    var ffmpeg: FFmpegTelemetry
    var system: SystemResourceTelemetry
}

enum SystemTelemetryLoader {
    static func load(currentURL: URL) async -> SystemTelemetryReport {
        let current = volumeTelemetry(for: currentURL, fallbackName: "CURRENT SECTOR")
        async let mounted = Task.detached(priority: .utility) {
            mountedVolumes()
        }.value
        async let system = Task.detached(priority: .utility) {
            SystemMonitor.sampleResources(for: currentURL)
        }.value
        let ffmpeg = ffmpegTelemetry()
        return SystemTelemetryReport(
            currentVolume: current,
            mountedVolumes: await mounted,
            ffmpeg: ffmpeg,
            system: await system
        )
    }

    static func sampleSystemResources(for volumeURL: URL) async -> SystemResourceTelemetry {
        await Task.detached(priority: .utility) {
            SystemMonitor.sampleResources(for: volumeURL)
        }.value
    }

    private static func ffmpegTelemetry() -> FFmpegTelemetry {
        FFmpegTelemetry(
            isAvailable: FFmpegLocator.isAvailable,
            ffmpegPath: FFmpegLocator.ffmpegPath,
            ffprobePath: FFmpegLocator.ffprobePath,
            hardwareH264: FFmpegLocator.supportsHardwareH264,
            statusLabel: FFmpegLocator.statusLabel
        )
    }

    private static func mountedVolumes() -> [VolumeTelemetry] {
        let root = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return urls
            .filter { url in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }
            .compactMap { volumeTelemetry(for: $0, fallbackName: $0.lastPathComponent.uppercased()) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func volumeTelemetry(for url: URL, fallbackName: String) -> VolumeTelemetry? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeLocalizedNameKey,
            .volumeNameKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }

        let name = values.volumeLocalizedName ?? values.volumeName ?? fallbackName
        let sector = VolumeSectorDetector.inspect(url: url)
        return VolumeTelemetry(
            id: url.path,
            name: name.uppercased(),
            path: url.path,
            totalBytes: values.volumeTotalCapacity.map(Int64.init),
            availableBytes: values.volumeAvailableCapacity.map(Int64.init),
            sectorKind: sector.kind,
            connectionLabel: sector.connection,
            isNetworkVolume: sector.isNetwork
        )
    }
}