import LCARSChronometry
import SwiftUI
import LCARSControls

enum EngineeringDisplayTab: String, CaseIterable, Identifiable {
    case systems = "SYSTEMS"
    case storage = "STORAGE"
    case preview = "PREVIEW"
    case ffmpeg = "FFMPEG"
    case network = "NETWORK"
    case status = "STATUS"

    var id: String { rawValue }
}

enum LCARSEngineeringWindowID {
    static let value = "lcars-engineering-display"
}

enum EngineeringDisplayPresentation {
    case modal
    case detached
}

struct LCARSEngineeringDisplayDialog: View {
    let containerSize: CGSize
    let onClose: () -> Void

    var body: some View {
        LCARSEngineeringDisplayPanel(
            containerSize: containerSize,
            presentation: .modal,
            onClose: onClose
        )
    }
}

struct LCARSEngineeringDisplayPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    /// Poll-driven metrics live here so ticks do not invalidate FileBrowserModel views.
    @EnvironmentObject private var telemetry: EngineeringTelemetryStore
    @EnvironmentObject private var chronometer: ChronometerStore
    @EnvironmentObject private var interfaceSettings: AlertAndInterfaceSettingsController
    @EnvironmentObject private var detachedWindows: DetachedWindowCoordinator
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    let containerSize: CGSize
    let presentation: EngineeringDisplayPresentation
    let onClose: () -> Void

    @State private var finderAutomation = TrashDirectoryLoader.automationStatus()

    private var isDetached: Bool {
        presentation == .detached
    }

    /// Compact panels keep all tabs fitting without a scrollbar at default window sizes.
    private let usesCompactLayout = true

    private var dialogWidth: CGFloat {
        switch presentation {
        case .modal:
            max(700, containerSize.width - metrics.scaled(24))
        case .detached:
            containerSize.width
        }
    }

    private var dialogHeight: CGFloat {
        switch presentation {
        case .modal:
            max(460, containerSize.height - metrics.scaled(24))
        case .detached:
            containerSize.height
        }
    }

    private var dialogChromeHeight: CGFloat {
        metrics.scaled(104)
    }

    private var tabAreaHeight: CGFloat {
        max(0, dialogHeight - dialogChromeHeight)
    }

    private var engineeringUsesColumns: Bool {
        dialogWidth >= metrics.scaled(680)
    }

    private var engineeringPanelSpacing: CGFloat {
        metrics.scaled(8)
    }

    @ViewBuilder
    private var engineeringTabArea: some View {
        tabContent
            .environment(\.lcarsEngineeringCompact, usesCompactLayout)
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(height: tabAreaHeight)
    }

    @ViewBuilder
    private func engineeringColumnLayout<Left: View, Right: View>(
        @ViewBuilder left: () -> Left,
        @ViewBuilder right: () -> Right
    ) -> some View {
        if engineeringUsesColumns {
            HStack(alignment: .top, spacing: engineeringPanelSpacing) {
                VStack(alignment: .leading, spacing: engineeringPanelSpacing) {
                    left()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: engineeringPanelSpacing) {
                    right()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: engineeringPanelSpacing) {
                left()
                right()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            LCARSSegmentControl(
                label: "ENGINEERING STATION",
                options: EngineeringDisplayTab.allCases.map(\.rawValue),
                selection: detachedWindows.engineeringDisplayTab.rawValue,
                activeColor: LCARSColors.cyan,
                inactiveColor: LCARSColors.lavender
            ) { label in
                if let tab = EngineeringDisplayTab(rawValue: label) {
                    detachedWindows.engineeringDisplayTab = tab
                }
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.vertical, metrics.scaled(6))

            engineeringTabArea
        }
        .frame(
            width: isDetached ? nil : dialogWidth,
            height: isDetached ? nil : dialogHeight
        )
        .frame(
            maxWidth: .infinity,
            maxHeight: isDetached ? .infinity : nil
        )
        .background(LCARS.panel)
        .modifier(EngineeringDisplayChrome(isDetached: isDetached, cornerRadius: metrics.cornerRadius))
        .textCase(.uppercase)
        .background {
            if isDetached {
                MediaPlayerWindowIdentifier(id: LCARSEngineeringWindowID.value)
            }
        }
        .onChange(of: detachedWindows.engineeringDisplayTab) { tab in
            if tab == .storage {
                Task { await browser.refreshStorageIntelligence() }
            }
        }
        .task {
            finderAutomation = TrashDirectoryLoader.automationStatus()
            await browser.refreshEngineeringTelemetry()
            while !Task.isCancelled {
                let selectedTab = detachedWindows.engineeringDisplayTab
                let fastFFmpegPoll = selectedTab == .ffmpeg && telemetry.pipelineTelemetry.isTranscoding
                let fastNetworkPoll = selectedTab == .network && telemetry.networkStagingTelemetry.isActive
                let fastPreviewPoll = selectedTab == .preview && telemetry.previewMediaTelemetry.needsFastPoll
                let fastPoll = fastFFmpegPoll || fastNetworkPoll || fastPreviewPoll
                let interval: UInt64 = fastPoll ? 250_000_000 : 1_500_000_000
                try? await Task.sleep(nanoseconds: interval)
                if fastFFmpegPoll {
                    await browser.syncPipelineTelemetry()
                } else if fastNetworkPoll {
                    browser.syncNetworkSectorTelemetry()
                } else if fastPreviewPoll {
                    await browser.syncPipelineTelemetry()
                    await browser.syncPreviewMediaTelemetry()
                } else {
                    await browser.refreshEngineeringSystemStats(includeStorage: selectedTab == .storage)
                }
                if selectedTab == .status {
                    finderAutomation = TrashDirectoryLoader.automationStatus()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: metrics.scaled(8)) {
            VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                Text("ENGINEERING DISPLAY")
                    .font(metrics.font(isDetached ? 16 : 14, weight: .bold))
                    .tracking(1.2)
                Text("SYSTEMS MONITOR — CPU · MEMORY · GPU · STORAGE · PREVIEW · FFMPEG · NETWORK · STATUS")
                    .font(metrics.font(isDetached ? 10.5 : 9.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
            }
            .foregroundStyle(.black)

            Spacer()

            if isDetached {
                Button("DOCK") {
                    browser.attachEngineeringDisplay()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Return engineering display to main window")
            } else {
                Button("DETACH") {
                    browser.detachEngineeringDisplay()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Open engineering display in a separate window")
            }

            Button("CLOSE") { onClose() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(10))
        .background(LCARSColors.cyan)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch detachedWindows.engineeringDisplayTab {
        case .systems:
            systemsPanel
        case .storage:
            storagePanel
        case .preview:
            previewMediaPanel
        case .ffmpeg:
            ffmpegPanel
        case .network:
            networkSectorPanel
        case .status:
            statusPanel
        }
    }

    private func thermalColor(for state: String) -> Color {
        switch state {
        case "CRITICAL": LCARS.alertRed
        case "ELEVATED": LCARS.alertYellow
        default: LCARSColors.cyan
        }
    }

    private func thermalAccent(for state: String) -> Color {
        switch state {
        case "CRITICAL": LCARSColors.red
        case "ELEVATED": LCARS.alertYellow
        default: LCARSColors.cyan
        }
    }

    @ViewBuilder
    private var systemsPanel: some View {
        let system = telemetry.engineeringTelemetry?.system
        if system == nil {
            LCARSSchematicPanel(title: "SYSTEM TELEMETRY", accent: LCARSColors.orange) {
                Text("ACQUIRING SENSOR DATA...")
                    .font(metrics.font(10, weight: .semibold))
                    .foregroundStyle(LCARS.dim)
            }
        } else {
            engineeringColumnLayout {
                systemsLeftColumn(system: system)
            } right: {
                systemsRightColumn(system: system)
            }
        }
    }

    @ViewBuilder
    private func systemsLeftColumn(system: SystemResourceTelemetry?) -> some View {
        if let processor = system?.processor {
            LCARSSchematicPanel(title: "PROCESSOR ARRAY", accent: LCARSColors.orange) {
                LCARSSchematicRow(label: "CPU", value: processor.model, valueColor: LCARSColors.peach)
                if usesCompactLayout {
                    LCARSSchematicRow(label: "CORES / LOAD", value: "\(processor.coreCount) · \(processor.loadLabel)", valueColor: LCARSColors.blue)
                } else {
                    LCARSSchematicRow(label: "CORES", value: "\(processor.coreCount)")
                    LCARSSchematicRow(label: "LOAD AVG", value: processor.loadLabel, valueColor: LCARSColors.blue)
                }
                LCARSSchematicRow(label: "UTILIZATION", value: processor.usageLabel, valueColor: LCARSColors.cyan)
                LCARSUsageBar(
                    fraction: processor.usagePercent / 100,
                    label: "CPU LOAD",
                    barColor: processor.usagePercent > 85 ? LCARSColors.red : LCARSColors.orange
                )
                LCARSSparkline(
                    samples: telemetry.engineeringMetricsHistory.cpuPercent,
                    maxValue: 100,
                    barColor: LCARSColors.orange,
                    label: "60S CPU HISTORY"
                )
            }
        }

        if let memory = system?.memory {
            let activeLabel = ByteCountFormatter.string(fromByteCount: Int64(memory.activeBytes), countStyle: .memory).uppercased()
            let wiredLabel = ByteCountFormatter.string(fromByteCount: Int64(memory.wiredBytes), countStyle: .memory).uppercased()
            let compressedLabel = ByteCountFormatter.string(fromByteCount: Int64(memory.compressedBytes), countStyle: .memory).uppercased()
            LCARSSchematicPanel(title: "MEMORY SUBSYSTEM", accent: LCARSColors.amber) {
                LCARSSchematicRow(label: "RESIDENT", value: memory.usedLabel)
                LCARSUsageBar(
                    fraction: memory.usedFraction,
                    label: "RAM UTILIZATION",
                    barColor: memory.usedFraction > 0.9 ? LCARSColors.red : LCARSColors.amber
                )
                if usesCompactLayout {
                    LCARSSchematicRow(label: "ACTIVE / WIRED", value: "\(activeLabel) · \(wiredLabel)")
                    LCARSSchematicRow(label: "COMPRESSED / SWAP", value: "\(compressedLabel) · \(memory.swapLabel)", valueColor: LCARSColors.lavender)
                } else {
                    LCARSSchematicRow(label: "ACTIVE", value: activeLabel)
                    LCARSSchematicRow(label: "WIRED", value: wiredLabel)
                    LCARSSchematicRow(label: "COMPRESSED", value: compressedLabel)
                    LCARSSchematicRow(label: "SWAP", value: memory.swapLabel, valueColor: LCARSColors.lavender)
                }
                if let swapFraction = memory.swapFraction {
                    LCARSUsageBar(
                        fraction: swapFraction,
                        label: "SWAP UTILIZATION",
                        barColor: swapFraction > 0.75 ? LCARSColors.red : LCARSColors.lavender
                    )
                }
                LCARSSparkline(
                    samples: telemetry.engineeringMetricsHistory.ramFraction,
                    maxValue: 1,
                    barColor: LCARSColors.amber,
                    label: "60S RAM HISTORY"
                )
            }
        }

        if let diskIO = system?.diskIO {
            LCARSSchematicPanel(title: "SECTOR I/O", accent: LCARSColors.blue) {
                LCARSSchematicRow(label: "VOLUME", value: diskIO.volumeLabel, valueColor: LCARSColors.peach)
                LCARSSchematicRow(
                    label: "THROUGHPUT",
                    value: diskIO.throughputLabel,
                    valueColor: diskIO.isNetworkVolume ? LCARSColors.lavender : LCARSColors.cyan
                )
                if !diskIO.isNetworkVolume {
                    if usesCompactLayout {
                        LCARSSchematicRow(
                            label: "READ / WRITE",
                            value: String(
                                format: "%.1f / %.1f MB/S",
                                diskIO.readMegabytesPerSecond,
                                diskIO.writeMegabytesPerSecond
                            ),
                            valueColor: LCARSColors.cyan
                        )
                    } else {
                        LCARSSchematicRow(
                            label: "READ",
                            value: String(format: "%.1f MB/S", diskIO.readMegabytesPerSecond),
                            valueColor: LCARSColors.cyan
                        )
                        LCARSSchematicRow(
                            label: "WRITE",
                            value: String(format: "%.1f MB/S", diskIO.writeMegabytesPerSecond),
                            valueColor: LCARSColors.blue
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func systemsRightColumn(system: SystemResourceTelemetry?) -> some View {
        if let power = system?.power {
            LCARSSchematicPanel(title: "THERMAL / POWER", accent: thermalAccent(for: power.thermalState)) {
                LCARSSchematicRow(
                    label: "THERMAL STATE",
                    value: power.thermalState,
                    valueColor: thermalColor(for: power.thermalState)
                )
                LCARSSchematicRow(
                    label: "POWER SOURCE",
                    value: power.powerSource,
                    valueColor: power.powerSource == "BATTERY" ? LCARS.alertYellow : LCARSColors.cyan
                )
                if let batteryLevel = power.batteryLevel {
                    LCARSSchematicRow(
                        label: "BATTERY",
                        value: "\(batteryLevel)%",
                        valueColor: batteryLevel < 20 ? LCARSColors.red : LCARSColors.blue
                    )
                }
                LCARSSchematicRow(
                    label: "LOW POWER MODE",
                    value: power.lowPowerModeEnabled ? "ENABLED" : "DISABLED",
                    valueColor: power.lowPowerModeEnabled ? LCARS.alertYellow : LCARS.dim
                )
            }
        }

        if let footprint = system?.appFootprint {
            LCARSSchematicPanel(title: "APP FOOTPRINT", accent: LCARSColors.purple) {
                LCARSSchematicRow(label: "RESIDENT RAM", value: footprint.residentLabel, valueColor: LCARSColors.cyan)
                LCARSSchematicRow(label: "VIRTUAL RAM", value: footprint.virtualLabel, valueColor: LCARSColors.peach)
                if usesCompactLayout {
                    LCARSSchematicRow(
                        label: "FILES / THREADS",
                        value: "\(footprint.openFileCount) · \(footprint.threadCount)",
                        valueColor: LCARSColors.blue
                    )
                } else {
                    LCARSSchematicRow(
                        label: "OPEN FILES",
                        value: "\(footprint.openFileCount)",
                        valueColor: LCARSColors.blue
                    )
                    LCARSSchematicRow(
                        label: "THREADS",
                        value: "\(footprint.threadCount)",
                        valueColor: LCARSColors.lavender
                    )
                }
            }
        }

        if let graphics = system?.graphics {
            LCARSSchematicPanel(title: usesCompactLayout ? "GRAPHICS / PLATFORM" : "GRAPHICS CORE", accent: LCARSColors.lavender) {
                LCARSSchematicRow(label: "GPU", value: graphics.deviceName, valueColor: LCARSColors.cyan)
                LCARSSchematicRow(label: "CORES", value: graphics.coreCountLabel, valueColor: LCARSColors.blue)
                LCARSSchematicRow(
                    label: "METAL",
                    value: graphics.supportsMetal ? "ONLINE" : "OFFLINE",
                    valueColor: graphics.supportsMetal ? LCARSColors.cyan : LCARSColors.red
                )
                LCARSSchematicRow(
                    label: "POWER PROFILE",
                    value: graphics.isLowPower ? "EFFICIENCY CORE" : "PERFORMANCE CORE",
                    valueColor: LCARSColors.blue
                )
                LCARSSchematicRow(
                    label: usesCompactLayout ? "REGISTRY" : "PLATFORM",
                    value: graphics.registryStatus,
                    valueColor: LCARSColors.peach
                )
                if usesCompactLayout, let platform = system?.platform {
                    LCARSSchematicRow(label: "HOST / OS", value: "\(platform.hostName) · \(platform.osVersion)")
                    LCARSSchematicRow(
                        label: "UPTIME / TASKS",
                        value: "\(platform.uptimeLabel) · \(platform.processCount)",
                        valueColor: LCARSColors.blue
                    )
                }
            }

            if !usesCompactLayout, let platform = system?.platform {
                LCARSSchematicPanel(title: "PLATFORM STATUS", accent: LCARSColors.cyan) {
                    LCARSSchematicRow(label: "HOST", value: platform.hostName)
                    LCARSSchematicRow(label: "OS", value: platform.osVersion)
                    LCARSSchematicRow(label: "UPTIME", value: platform.uptimeLabel, valueColor: LCARSColors.blue)
                    LCARSSchematicRow(label: "TASKS", value: "\(platform.processCount)")
                }
            }
        } else if let platform = system?.platform {
            LCARSSchematicPanel(title: "PLATFORM STATUS", accent: LCARSColors.cyan) {
                LCARSSchematicRow(label: "HOST", value: platform.hostName)
                LCARSSchematicRow(label: "OS", value: platform.osVersion)
                LCARSSchematicRow(label: "UPTIME", value: platform.uptimeLabel, valueColor: LCARSColors.blue)
                LCARSSchematicRow(label: "TASKS", value: "\(platform.processCount)")
            }
        }
    }

    @ViewBuilder
    private var storagePanel: some View {
        if let report = telemetry.engineeringTelemetry {
            engineeringColumnLayout {
                storageLeftColumn(report: report)
            } right: {
                storageRightColumn()
            }
        } else {
            LCARSSchematicPanel(title: "STORAGE & VOLUMES", accent: LCARSColors.amber) {
                Text("STORAGE TELEMETRY UNAVAILABLE")
                    .font(metrics.font(10, weight: .semibold))
                    .foregroundStyle(LCARS.dim)
            }
        }
    }

    @ViewBuilder
    private func storageLeftColumn(report: SystemTelemetryReport) -> some View {
        if let current = report.currentVolume {
            LCARSSchematicPanel(title: "CURRENT SECTOR", accent: LCARSColors.amber) {
                volumeSectorCard(current, title: nil, compact: usesCompactLayout)
                LCARSSchematicRow(label: "CAPACITY", value: current.capacityLabel)
            }
        } else {
            LCARSSchematicPanel(title: "CURRENT SECTOR", accent: LCARSColors.amber) {
                Text("STORAGE TELEMETRY UNAVAILABLE")
                    .font(metrics.font(10, weight: .semibold))
                    .foregroundStyle(LCARS.dim)
            }
        }

        mountedSectorsPanel(
            volumes: otherVolumeMounts(report: report),
            emptyWhenNoCurrent: report.currentVolume == nil
        )
    }

    @ViewBuilder
    private func storageRightColumn() -> some View {
        capacityForecastPanel
        trashManifestPanel
        sectorAnalysisPanel
    }

    @ViewBuilder
    private var networkSectorPanel: some View {
        let cacheStats = telemetry.networkCacheStats
        let staging = telemetry.networkStagingTelemetry

        engineeringColumnLayout {
            LCARSSchematicPanel(title: "NETWORK MEDIA CACHE", accent: LCARSColors.cyan) {
                LCARSSchematicRow(label: "FILES / SIZE", value: "\(cacheStats.fileCount) · \(cacheStats.sizeLabel)", valueColor: LCARSColors.blue)
                LCARSSchematicRow(
                    label: "STAGING",
                    value: staging.statusLabel,
                    valueColor: staging.isActive ? LCARS.alertYellow : LCARSColors.cyan
                )
                if staging.isActive, let liveRate = staging.liveMegabytesPerSecond {
                    LCARSSchematicRow(
                        label: "LIVE RATE",
                        value: String(format: "%.1f MB/S", liveRate),
                        valueColor: LCARS.alertYellow
                    )
                }
                if staging.isActive, let fraction = staging.progressFraction {
                    LCARSUsageBar(
                        fraction: fraction,
                        label: "STAGE PROGRESS",
                        barColor: LCARS.alertYellow
                    )
                }
                LCARSSegmentControl(
                    label: "NETWORK STAGE",
                    options: NetworkMediaStagingMode.allCases.map(\.label),
                    selection: NetworkMediaStagingSettings.loadMode().label,
                    activeColor: LCARSColors.blue,
                    inactiveColor: LCARS.dim
                ) { label in
                    if let mode = NetworkMediaStagingMode.allCases.first(where: { $0.label == label }) {
                        NetworkMediaStagingSettings.saveMode(mode)
                        browser.setStatus("NETWORK STAGE — \(mode.label)")
                    }
                }
                .padding(.top, metrics.scaled(4))
                .help("AUTO stages MKV/WebM/etc.; native MP4/MOV may stream. ALWAYS STAGE copies all network media locally when space allows.")

                Button("PURGE CACHE") {
                    browser.purgeNetworkMediaCache()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                .disabled(!NetworkMediaCache.canPurgeCache)
                .help(
                    NetworkMediaCache.canPurgeCache
                        ? "Remove locally staged network media."
                        : "Unavailable while a staging copy is in progress."
                )
                .padding(.top, metrics.scaled(4))
            }
        } right: {
            if let report = telemetry.engineeringTelemetry {
                if let current = report.currentVolume {
                    LCARSSchematicPanel(title: "CURRENT SECTOR", accent: LCARSColors.amber) {
                        volumeSectorCard(current, title: nil, compact: usesCompactLayout)
                    }
                }

                mountedSectorsPanel(
                    volumes: uniqueVolumeMounts(report: report),
                    emptyWhenNoCurrent: false
                )
            }
        }
    }

    @ViewBuilder
    private func mountedSectorsPanel(volumes: [VolumeTelemetry], emptyWhenNoCurrent: Bool) -> some View {
        if !volumes.isEmpty {
            let mountLimit = usesCompactLayout ? (engineeringUsesColumns ? 2 : 3) : 4
            let visibleMounts = Array(volumes.prefix(mountLimit))
            LCARSSchematicPanel(title: "MOUNTED SECTORS", accent: LCARSColors.blue) {
                ForEach(visibleMounts) { volume in
                    volumeSectorCard(volume, title: nil, compact: usesCompactLayout)
                }
                if volumes.count > visibleMounts.count {
                    LCARSSchematicRow(
                        label: "ADDITIONAL",
                        value: "\(volumes.count - visibleMounts.count) MORE MOUNT(S)",
                        valueColor: LCARS.dim
                    )
                }
            }
        } else if emptyWhenNoCurrent {
            LCARSSchematicPanel(title: "MOUNTED SECTORS", accent: LCARSColors.blue) {
                Text("NO MOUNTED VOLUMES DETECTED")
                    .font(metrics.font(10, weight: .semibold))
                    .foregroundStyle(LCARS.dim)
            }
        }
    }

    @ViewBuilder
    private func volumeSectorCard(_ volume: VolumeTelemetry, title: String?, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(compact ? 2 : 4)) {
            if let title {
                Text(title)
                    .font(metrics.font(8, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(LCARSColors.cyan)
                    .padding(.bottom, metrics.scaled(2))
            }

            if compact {
                LCARSSchematicRow(label: volume.name, value: volume.usedLabel)
                LCARSSchematicRow(
                    label: "TYPE / LINK",
                    value: "\(volume.sectorKind) · \(volume.connectionLabel)",
                    valueColor: sectorKindColor(volume.sectorKind)
                )
                LCARSSchematicRow(label: "PATH", value: volume.path, valueColor: LCARSColors.peach)
            } else {
                LCARSSchematicRow(label: volume.name, value: volume.usedLabel)
                LCARSSchematicRow(
                    label: "TYPE",
                    value: volume.sectorKind,
                    valueColor: sectorKindColor(volume.sectorKind)
                )
                LCARSSchematicRow(
                    label: "LINK",
                    value: volume.connectionLabel,
                    valueColor: volume.isNetworkVolume ? LCARSColors.lavender : LCARSColors.cyan
                )
                LCARSSchematicRow(label: "PATH", value: volume.path, valueColor: LCARSColors.peach)
            }
            if let fraction = volume.usedFraction {
                LCARSUsageBar(
                    fraction: fraction,
                    label: "CAPACITY",
                    barColor: fraction > 0.9 ? LCARSColors.red : LCARSColors.lavender
                )
            }
        }
        .padding(.bottom, metrics.scaled(compact ? 4 : 8))
    }

    private func sectorKindColor(_ kind: String) -> Color {
        switch kind {
        case "SMB", "NFS": LCARSColors.lavender
        case "ICLOUD DRIVE": LCARSColors.blue
        case "APFS", "HFS+": LCARSColors.cyan
        case "EXFAT": LCARSColors.peach
        default: LCARS.dim
        }
    }

    private func uniqueVolumeMounts(report: SystemTelemetryReport) -> [VolumeTelemetry] {
        var seen = Set<String>()
        var volumes: [VolumeTelemetry] = []
        for volume in report.mountedVolumes {
            guard seen.insert(volume.path).inserted else { continue }
            volumes.append(volume)
        }
        return volumes
    }

    private func otherVolumeMounts(report: SystemTelemetryReport) -> [VolumeTelemetry] {
        let currentPath = report.currentVolume?.path
        return uniqueVolumeMounts(report: report).filter { volume in
            guard let currentPath else { return true }
            return volume.path != currentPath
        }
    }

    @ViewBuilder
    private var previewMediaPanel: some View {
        let preview = self.telemetry.previewMediaTelemetry

        engineeringColumnLayout {
            LCARSSchematicPanel(title: "PLAYBACK BACKEND", accent: LCARSColors.cyan) {
                LCARSSchematicRow(
                    label: "STATUS / MEDIA",
                    value: preview.isActive
                        ? "\(preview.playbackState) · \(preview.mediaKind)"
                        : "IDLE · NONE",
                    valueColor: preview.playbackState == "PLAYING" ? LCARSColors.cyan : LCARSColors.blue
                )
                LCARSSchematicRow(
                    label: "FILE",
                    value: preview.fileName ?? "NO MEDIA LOADED",
                    valueColor: preview.isActive ? LCARSColors.peach : LCARS.dim
                )
                LCARSSchematicRow(
                    label: "BACKEND",
                    value: preview.playbackBackend,
                    valueColor: previewBackendColor(preview.playbackBackend)
                )
                if let auxiliary = preview.auxiliaryBackend {
                    LCARSSchematicRow(label: "SERVING", value: auxiliary, valueColor: LCARSColors.lavender)
                }
                if let mode = preview.modeLabel {
                    LCARSSchematicRow(label: "MODE", value: mode, valueColor: LCARS.alertYellow)
                }
            }

            LCARSSchematicPanel(title: "SOURCE PATHS", accent: LCARSColors.blue) {
                LCARSSchematicRow(
                    label: "SOURCE",
                    value: preview.sourcePath ?? "—",
                    valueColor: LCARSColors.peach
                )
                LCARSSchematicRow(
                    label: "STAGED CACHE",
                    value: preview.stagedCachePath ?? "—",
                    valueColor: preview.stagedCachePath != nil ? LCARSColors.cyan : LCARS.dim
                )
            }

            LCARSSchematicPanel(title: "TRANSCODE / PROGRESS", accent: LCARSColors.orange) {
                if let progress = preview.transcodeProgress {
                    LCARSUsageBar(
                        fraction: progress,
                        label: preview.transcodeProgressLabel ?? "TRANSCODE PROGRESS",
                        barColor: LCARS.alertYellow
                    )
                } else {
                    LCARSSchematicRow(
                        label: "PROGRESS",
                        value: preview.transcodeProgressLabel ?? "—",
                        valueColor: LCARS.dim
                    )
                }
            }
        } right: {
            LCARSSchematicPanel(title: "CODEC READOUT", accent: LCARSColors.purple) {
                LCARSSchematicRow(
                    label: "VIDEO / AUDIO",
                    value: "\(preview.videoCodec ?? "—") · \(preview.audioCodec ?? "—")",
                    valueColor: LCARSColors.cyan
                )
            }

            LCARSSchematicPanel(title: "QUEUE TELEMETRY", accent: LCARSColors.lavender) {
                LCARSSchematicRow(label: "TRACK / SCOPE", value: "\(preview.queueTrackLabel) · \(preview.queueScope)", valueColor: LCARSColors.cyan)
                LCARSSchematicRow(
                    label: "SHUFFLE / REPEAT",
                    value: "\(preview.shuffleLabel) · \(preview.repeatLabel)",
                    valueColor: LCARSColors.peach
                )
                LCARSSchematicRow(
                    label: "AUTO-ADVANCE",
                    value: preview.autoAdvanceLabel,
                    valueColor: preview.autoAdvanceLabel == "ON" ? LCARSColors.cyan : LCARS.dim
                )
            }
        }
    }

    private func previewBackendColor(_ backend: String) -> Color {
        switch backend {
        case "WEBKIT": LCARSColors.lavender
        case "FFMPEG", "FFMPEG HLS", "FFMPEG TRANSCODE": LCARS.alertYellow
        case "LOCAL MEDIA SERVER", "STAGING": LCARSColors.blue
        case "AVPLAYER": LCARSColors.cyan
        case "IDLE", "LOADING": LCARS.dim
        default: LCARSColors.peach
        }
    }

    @ViewBuilder
    private var capacityForecastPanel: some View {
        let forecast = telemetry.capacityForecast
        LCARSSchematicPanel(title: "CAPACITY FORECAST", accent: LCARSColors.lavender) {
            LCARSSchematicRow(
                label: "PROJECTION",
                value: forecast.label,
                valueColor: forecast == .stable ? LCARSColors.cyan : LCARSColors.peach
            )
        }
    }

    @ViewBuilder
    private var trashManifestPanel: some View {
        let manifest = telemetry.trashManifest
        LCARSSchematicPanel(title: "TRASH MANIFEST", accent: LCARSColors.salmon) {
            LCARSSchematicRow(
                label: "STATUS",
                value: manifest.statusLabel,
                valueColor: manifest.isAvailable ? LCARSColors.cyan : LCARSColors.red
            )
            LCARSSchematicRow(
                label: "ITEMS / SIZE",
                value: manifest.isAvailable
                    ? "\(manifest.itemCount) · \(manifest.totalSizeLabel)"
                    : "—",
                valueColor: LCARSColors.blue
            )
            LCARSSchematicRow(
                label: "RECLAIMABLE",
                value: manifest.isAvailable
                    ? ByteCountFormatter.string(fromByteCount: manifest.totalBytes, countStyle: .file).uppercased()
                    : "—",
                valueColor: manifest.isAvailable && manifest.totalBytes > 0 ? LCARS.alertYellow : LCARSColors.cyan
            )
        }
    }

    @ViewBuilder
    private var sectorAnalysisPanel: some View {
        let analysis = telemetry.sectorAnalysis
        let scan = telemetry.sectorScanReport
        LCARSSchematicPanel(title: "SECTOR ANALYSIS", accent: LCARSColors.orange) {
            LCARSSchematicRow(label: "FOLDER", value: analysis.folderName, valueColor: LCARSColors.peach)
            LCARSSchematicRow(
                label: "ENTRIES / HIDDEN",
                value: "\(analysis.entryCount) · \(analysis.hiddenCount)",
                valueColor: LCARSColors.blue
            )
            LCARSSchematicRow(
                label: "LARGEST FILE",
                value: analysis.largestFileLabel,
                valueColor: LCARSColors.cyan
            )
            LCARSSchematicRow(
                label: "OLDEST MODIFIED",
                value: analysis.oldestFileLabel,
                valueColor: LCARSColors.blue
            )

            if let scan {
                LCARSSchematicRow(
                    label: "SCAN RESULT",
                    value: scan.statusLabel,
                    valueColor: scan.isClear ? LCARSColors.cyan : LCARS.alertYellow
                )
                if !scan.brokenSymlinks.isEmpty {
                    LCARSSchematicRow(
                        label: "BROKEN LINKS",
                        value: scan.brokenSymlinks.map { $0.uppercased() }.joined(separator: ", "),
                        valueColor: LCARSColors.red
                    )
                }
                if !scan.permissionDenials.isEmpty {
                    LCARSSchematicRow(
                        label: "DENIED",
                        value: scan.permissionDenials.map { $0.uppercased() }.joined(separator: ", "),
                        valueColor: LCARSColors.red
                    )
                }
            }

            Button(telemetry.isSectorScanning ? "SCANNING..." : "SCAN SECTOR") {
                browser.scanCurrentSector()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            .disabled(telemetry.isSectorScanning)
            .padding(.top, metrics.scaled(4))
        }
    }

    @ViewBuilder
    private var statusPanel: some View {
        engineeringColumnLayout {
            hullIntegrityPanel
            operationsLogPanel
            vesselStatusPanel
        } right: {
            interfacePanel
            permissionsPanel
        }
    }

    private var operationsLogMaxHeight: CGFloat {
        engineeringUsesColumns ? metrics.scaled(92) : metrics.scaled(120)
    }

    private var hullIntegrityPanel: some View {
        let alert = interfaceSettings.alertMode
        let integrityFraction: Double = switch alert {
        case .nominal: 1.0
        case .yellowAlert: 0.68
        case .redAlert: 0.32
        }
        let integrityLabel: String = if interfaceSettings.alertPosture != .nominal {
            interfaceSettings.alertPosture.hullIntegrityLabel
        } else {
            switch alert {
            case .nominal: "NOMINAL — ALL SYSTEMS GO"
            case .yellowAlert: "CAUTION — OPERATIONS IN PROGRESS"
            case .redAlert: "BREACH DETECTED — REVIEW STATUS"
            }
        }
        let barColor: Color = switch alert {
        case .nominal: LCARSColors.cyan
        case .yellowAlert: LCARS.alertYellow
        case .redAlert: LCARS.alertRed
        }
        let accent: Color = switch alert {
        case .nominal: LCARSColors.cyan
        case .yellowAlert: LCARS.alertYellow
        case .redAlert: LCARSColors.red
        }

        return LCARSSchematicPanel(title: "HULL INTEGRITY", accent: accent) {
            LCARSSchematicRow(
                label: "ALERT LEVEL",
                value: alert.rawValue,
                valueColor: barColor
            )
            LCARSSchematicRow(
                label: "INTEGRITY",
                value: integrityLabel,
                valueColor: barColor
            )
            LCARSUsageBar(
                fraction: integrityFraction,
                label: "HULL INTEGRITY",
                barColor: barColor
            )
            LCARSSchematicRow(
                label: "OPERATIONS",
                value: browser.isProcessing ? "ACTIVE" : "STANDBY",
                valueColor: browser.isProcessing ? LCARS.alertYellow : LCARSColors.blue
            )
        }
    }

    private var operationsLogPanel: some View {
        LCARSSchematicPanel(title: "OPERATIONS LOG", accent: LCARSColors.orange) {
            if browser.operationsLog.isEmpty {
                Text("AWAITING DIAGNOSTIC EVENTS...")
                    .font(metrics.monoFont(8.5))
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: metrics.scaled(3)) {
                            ForEach(browser.operationsLog) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: metrics.scaled(6)) {
                                    Text(entry.timeLabel)
                                        .font(metrics.monoFont(7.5))
                                        .foregroundStyle(LCARS.dim)
                                        .frame(width: metrics.scaled(52), alignment: .leading)

                                    Text(entry.channelLabel)
                                        .font(metrics.font(7.5, weight: .bold))
                                        .foregroundStyle(entry.textColor)
                                        .frame(width: metrics.scaled(36), alignment: .leading)

                                    Text(entry.message)
                                        .font(metrics.monoFont(8))
                                        .foregroundStyle(entry.textColor)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .id(entry.id)
                            }
                        }
                        .padding(.vertical, metrics.scaled(2))
                    }
                    .frame(maxHeight: operationsLogMaxHeight)
                    .onChange(of: browser.operationsLog.first?.id) { _ in
                        if let latestID = browser.operationsLog.first?.id {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(latestID, anchor: .top)
                            }
                        }
                    }
                }
            }
        }
    }

    private var interfacePanel: some View {
        LCARSSchematicPanel(title: "INTERFACE", accent: LCARSColors.lavender) {
            LCARSSegmentControl(
                label: "UI SOUND",
                options: ["ENABLED", "MUTED"],
                selection: interfaceSettings.soundEnabled ? "ENABLED" : "MUTED",
                activeColor: LCARSColors.lavender,
                inactiveColor: LCARS.dim
            ) { label in
                browser.setSoundEnabled(label == "ENABLED")
            }

            LCARSSegmentControl(
                label: "COMPUTER VOICE",
                options: ["ONLINE", "OFFLINE"],
                selection: interfaceSettings.voiceEnabled ? "ONLINE" : "OFFLINE",
                activeColor: LCARSColors.purple,
                inactiveColor: LCARS.dim
            ) { label in
                browser.setVoiceEnabled(label == "ONLINE")
            }
            .padding(.top, metrics.scaled(2))

            LCARSSegmentControl(
                label: "STARDATE MODE",
                options: StardateMode.allCases.map(\.rawValue),
                selection: chronometer.stardateMode.rawValue,
                activeColor: LCARSColors.blue,
                inactiveColor: LCARSColors.peach
            ) { label in
                if let mode = StardateMode(rawValue: label) {
                    browser.setStardateMode(mode)
                }
            }
            .padding(.top, metrics.scaled(2))

            LCARSSegmentControl(
                label: "STARDATE CLOCK",
                options: ["LOCAL", "UTC"],
                selection: chronometer.stardateUseUTC ? "UTC" : "LOCAL",
                activeColor: LCARSColors.cyan,
                inactiveColor: LCARSColors.lavender
            ) { label in
                browser.setStardateUseUTC(label == "UTC")
            }
            .padding(.top, metrics.scaled(2))

            LCARSSegmentControl(
                label: "ALERT POSTURE",
                options: LCARSAlertPosture.allCases.map(\.rawValue),
                selection: interfaceSettings.alertPosture.rawValue,
                activeColor: interfaceSettings.alertPosture == .redAlert ? LCARS.alertRed
                    : (interfaceSettings.alertPosture == .yellowAlert ? LCARS.alertYellow : LCARSColors.orange),
                inactiveColor: LCARS.dim
            ) { label in
                if let posture = LCARSAlertPosture(rawValue: label) {
                    browser.setAlertPosture(posture)
                }
            }
            .padding(.top, metrics.scaled(2))

            if interfaceSettings.isAlertPostureActive {
                Button("STAND DOWN") {
                    browser.dismissAlertPosture()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .padding(.top, metrics.scaled(2))
            }
        }
    }

    private var permissionsPanel: some View {
        let sectorAccess = Self.pathAccessStatus(for: navigation.currentURL)
        return LCARSSchematicPanel(title: "PERMISSIONS", accent: LCARSColors.salmon) {
            LCARSSchematicRow(
                label: "FINDER AUTOMATION",
                value: finderAutomation.statusLabel,
                valueColor: finderAutomation.isAuthorized ? LCARSColors.cyan : LCARSColors.red
            )
            if let detail = finderAutomation.detail {
                LCARSSchematicRow(label: "TRASH API", value: detail, valueColor: LCARSColors.peach)
            }
            LCARSSchematicRow(
                label: "CURRENT SECTOR",
                value: "\(sectorAccess.label) · \(navigation.currentURL.path)",
                valueColor: sectorAccess.color
            )
            if browser.directoryLoadFailed {
                LCARSSchematicRow(
                    label: "LAST ERROR",
                    value: browser.lastDirectoryError.isEmpty
                        ? "DIRECTORY LOAD FAILED"
                        : browser.lastDirectoryError,
                    valueColor: LCARSColors.red
                )
            } else {
                LCARSSchematicRow(label: "LAST ERROR", value: "NONE", valueColor: LCARSColors.cyan)
            }
        }
    }

    private var vesselStatusPanel: some View {
        LCARSSchematicPanel(title: "VESSEL STATUS", accent: LCARSColors.blue) {
            LCARSSchematicRow(label: "REGISTRY / CLASS", value: "NCC-1701-D · GALAXY CLASS", valueColor: LCARSColors.cyan)
            LCARSSchematicRow(label: "SAUCER / SCHEMATIC", value: "STANDBY · ENTERPRISE-D", valueColor: LCARSColors.peach)

            Button("OPEN VESSEL SCHEMATIC") {
                browser.showEnterpriseSchematic()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
            .padding(.top, metrics.scaled(4))
        }
    }

    private struct PathAccessStatus {
        let label: String
        let color: Color
    }

    private static func pathAccessStatus(for url: URL) -> PathAccessStatus {
        let path = url.standardizedFileURL.path
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false

        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return PathAccessStatus(label: "NOT FOUND", color: LCARSColors.red)
        }
        guard fileManager.isReadableFile(atPath: path) else {
            return PathAccessStatus(label: "READ DENIED", color: LCARSColors.red)
        }
        if isDirectory.boolValue, !fileManager.isExecutableFile(atPath: path) {
            return PathAccessStatus(label: "TRAVERSE DENIED", color: LCARSColors.red)
        }
        return PathAccessStatus(label: "CLEAR", color: LCARSColors.cyan)
    }

    @ViewBuilder
    private var ffmpegPanel: some View {
        let pipeline = telemetry.pipelineTelemetry
        let capabilities = telemetry.pipelineCapabilities

        engineeringColumnLayout {
            if let ffmpeg = telemetry.engineeringTelemetry?.ffmpeg {
                LCARSSchematicPanel(title: "FFMPEG MEDIA PIPELINE", accent: LCARSColors.purple) {
                    LCARSSchematicRow(
                        label: "STATUS",
                        value: ffmpeg.isAvailable ? "ONLINE" : "OFFLINE",
                        valueColor: ffmpeg.isAvailable ? LCARSColors.cyan : LCARSColors.red
                    )
                    LCARSSchematicRow(label: "FFMPEG", value: ffmpeg.ffmpegPath ?? "NOT FOUND", valueColor: LCARSColors.peach)
                    LCARSSchematicRow(label: "FFPROBE", value: ffmpeg.ffprobePath ?? "NOT FOUND", valueColor: LCARSColors.peach)
                    LCARSSchematicRow(
                        label: "HARDWARE H.264",
                        value: ffmpeg.hardwareH264 ? "VIDEOTOOLBOX READY" : "UNAVAILABLE",
                        valueColor: ffmpeg.hardwareH264 ? LCARSColors.cyan : LCARS.dim
                    )
                    LCARSSchematicRow(label: "SUMMARY", value: ffmpeg.statusLabel, valueColor: LCARSColors.blue)
                }
            } else {
                LCARSSchematicPanel(title: "FFMPEG MEDIA PIPELINE", accent: LCARSColors.purple) {
                    Text("PIPELINE STATUS LOADING...")
                        .font(metrics.font(10, weight: .semibold))
                        .foregroundStyle(LCARS.dim)
                }
            }

            LCARSSchematicPanel(title: "LIVE PIPELINE STATUS", accent: LCARSColors.cyan) {
                LCARSSchematicRow(
                    label: "ENCODER",
                    value: pipeline.isTranscoding ? "TRANSCODING" : "IDLE",
                    valueColor: pipeline.isTranscoding ? LCARS.alertYellow : LCARSColors.blue
                )
                LCARSSchematicRow(
                    label: "PID / ELAPSED",
                    value: "\(pipeline.processIDLabel) · \(pipeline.elapsedLabel)",
                    valueColor: pipeline.isTranscoding ? LCARSColors.peach : LCARS.dim
                )
                LCARSSchematicRow(
                    label: "FPS / HLS",
                    value: "\(pipeline.estimatedFPSLabel) · \(pipeline.hlsSegmentCountLabel)",
                    valueColor: pipeline.isTranscoding ? LCARSColors.cyan : LCARS.dim
                )
            }
        } right: {
            LCARSSchematicPanel(title: "CAPABILITY MATRIX", accent: LCARSColors.blue) {
                pipelineCapabilityRow("VIDEOTOOLBOX", enabled: capabilities.videoToolbox)
                pipelineCapabilityRow("WEBM INLINE", enabled: capabilities.webmInline)
                pipelineCapabilityRow("7Z ARCHIVE", enabled: capabilities.sevenZipArchive)
                pipelineCapabilityRow("QUICK LOOK", enabled: capabilities.quickLook)
                pipelineCapabilityRow("FINDER TRASH API", enabled: capabilities.finderTrashAPI)
            }

            LCARSSchematicPanel(title: "PIPELINE DIAGNOSTIC", accent: LCARSColors.orange) {
                if let target = browser.pipelineTestTargetName {
                    LCARSSchematicRow(label: "TARGET", value: target, valueColor: LCARSColors.peach)
                } else {
                    LCARSSchematicRow(label: "TARGET", value: "NO MEDIA SELECTED", valueColor: LCARS.dim)
                }

                if let result = telemetry.pipelineTestResult {
                    LCARSSchematicRow(
                        label: "VERDICT",
                        value: result.verdict.rawValue,
                        valueColor: pipelineVerdictColor(result.verdict)
                    )
                    LCARSSchematicRow(label: "DETAIL", value: result.detail, valueColor: LCARSColors.blue)
                }

                Button("RUN PIPELINE TEST") {
                    browser.runPipelineTest()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                .padding(.top, metrics.scaled(4))
            }
        }
    }

    private func pipelineCapabilityRow(_ label: String, enabled: Bool) -> some View {
        LCARSSchematicRow(
            label: label,
            value: enabled ? "✓ ONLINE" : "✗ OFFLINE",
            valueColor: enabled ? LCARSColors.cyan : LCARSColors.red
        )
    }

    private func pipelineVerdictColor(_ verdict: MediaPipelineVerdict) -> Color {
        switch verdict {
        case .playable: LCARSColors.cyan
        case .needsWebKit: LCARSColors.lavender
        case .needsTranscode: LCARS.alertYellow
        case .notMedia, .probeFailed: LCARSColors.red
        }
    }
}

private struct EngineeringDisplayChrome: ViewModifier {
    let isDetached: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if isDetached {
            content
        } else {
            content
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(LCARSColors.cyan, lineWidth: 2)
                )
        }
    }
}