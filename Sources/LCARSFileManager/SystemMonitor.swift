import Darwin
import Darwin.Mach
import Foundation
import IOKit
import IOKit.ps
import Metal

struct ProcessorTelemetry: Equatable {
    let model: String
    let coreCount: Int
    let usagePercent: Double
    let load1: Double
    let load5: Double
    let load15: Double

    var usageLabel: String {
        String(format: "%.0f%%", usagePercent)
    }

    var loadLabel: String {
        String(format: "%.2f / %.2f / %.2f", load1, load5, load15)
    }
}

struct MemoryTelemetry: Equatable {
    let totalBytes: UInt64
    let usedBytes: UInt64
    let activeBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let freeBytes: UInt64
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(usedBytes) / Double(totalBytes))
    }

    var swapFraction: Double? {
        guard swapTotalBytes > 0 else { return nil }
        return min(1, Double(swapUsedBytes) / Double(swapTotalBytes))
    }

    var usedLabel: String {
        "\(byteLabel(usedBytes)) / \(byteLabel(totalBytes))"
    }

    var swapLabel: String {
        guard swapTotalBytes > 0 else {
            return swapUsedBytes > 0 ? byteLabel(swapUsedBytes) : "NONE"
        }
        return "\(byteLabel(swapUsedBytes)) / \(byteLabel(swapTotalBytes))"
    }

    private func byteLabel(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }
}

struct GraphicsTelemetry: Equatable {
    let deviceName: String
    let coreCount: Int?
    let isLowPower: Bool
    let supportsMetal: Bool
    let registryStatus: String

    var coreCountLabel: String {
        guard let coreCount else { return "UNKNOWN" }
        return "\(coreCount)"
    }
}

struct PlatformTelemetry: Equatable {
    let hostName: String
    let osVersion: String
    let uptimeSeconds: TimeInterval
    let processCount: Int

    var uptimeLabel: String {
        let total = Int(uptimeSeconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return "\(days)D \(hours)H \(minutes)M"
        }
        if hours > 0 {
            return "\(hours)H \(minutes)M"
        }
        return "\(minutes)M"
    }
}

struct PowerTelemetry: Equatable {
    let thermalState: String
    let powerSource: String
    let batteryLevel: Int?
    let lowPowerModeEnabled: Bool
}

struct DiskIOTelemetry: Equatable {
    let readMegabytesPerSecond: Double
    let writeMegabytesPerSecond: Double
    let isNetworkVolume: Bool
    let volumeLabel: String

    var throughputLabel: String {
        if isNetworkVolume {
            return "REMOTE SECTOR — NO LOCAL BLOCK I/O"
        }
        let read = String(format: "%.1f MB/S IN", readMegabytesPerSecond)
        let write = String(format: "%.1f MB/S OUT", writeMegabytesPerSecond)
        return "\(read) · \(write)"
    }
}

struct AppFootprintTelemetry: Equatable {
    let residentBytes: UInt64
    let virtualBytes: UInt64
    let openFileCount: Int
    let threadCount: Int

    var residentLabel: String {
        ByteCountFormatter.string(fromByteCount: Int64(residentBytes), countStyle: .memory).uppercased()
    }

    var virtualLabel: String {
        ByteCountFormatter.string(fromByteCount: Int64(virtualBytes), countStyle: .memory).uppercased()
    }
}

struct SystemResourceTelemetry: Equatable {
    let processor: ProcessorTelemetry
    let memory: MemoryTelemetry
    let graphics: GraphicsTelemetry
    let platform: PlatformTelemetry
    let power: PowerTelemetry
    let diskIO: DiskIOTelemetry
    let appFootprint: AppFootprintTelemetry
    let sampledAt: Date
}

enum SystemMonitor {
    private static var previousCPUSample: CPUSample?
    private static var previousDiskIO: DiskIOCumulative?
    private static let sampleLock = NSLock()

    static func sampleResources(for volumeURL: URL) -> SystemResourceTelemetry {
        sampleLock.lock()
        defer { sampleLock.unlock() }

        let current = readCPUSample()
        let usage: Double
        if let current, let previous = previousCPUSample {
            usage = cpuUsagePercent(previous: previous, current: current)
        } else {
            usage = 0
        }
        if let current {
            previousCPUSample = current
        }

        let sampledAt = Date()
        let diskIO = diskIOTelemetry(for: volumeURL, sampledAt: sampledAt)

        return SystemResourceTelemetry(
            processor: processorTelemetry(usagePercent: usage),
            memory: memoryTelemetry(),
            graphics: graphicsTelemetry(),
            platform: platformTelemetry(),
            power: powerTelemetry(),
            diskIO: diskIO,
            appFootprint: appFootprintTelemetry(),
            sampledAt: sampledAt
        )
    }

    private struct CPUSample: Equatable {
        let user: UInt32
        let system: UInt32
        let idle: UInt32
        let nice: UInt32
    }

    private static func readCPUSample() -> CPUSample? {
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        var numCPUs: natural_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard result == KERN_SUCCESS, let cpuInfo else { return nil }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.size)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        var user: UInt32 = 0
        var system: UInt32 = 0
        var idle: UInt32 = 0
        var nice: UInt32 = 0

        for index in 0..<Int(numCPUs) {
            let offset = Int(CPU_STATE_MAX) * index
            user &+= UInt32(cpuInfo[offset + Int(CPU_STATE_USER)])
            system &+= UInt32(cpuInfo[offset + Int(CPU_STATE_SYSTEM)])
            idle &+= UInt32(cpuInfo[offset + Int(CPU_STATE_IDLE)])
            nice &+= UInt32(cpuInfo[offset + Int(CPU_STATE_NICE)])
        }

        return CPUSample(user: user, system: system, idle: idle, nice: nice)
    }

    private static func cpuUsagePercent(previous: CPUSample, current: CPUSample) -> Double {
        let userDelta = current.user &- previous.user
        let systemDelta = current.system &- previous.system
        let idleDelta = current.idle &- previous.idle
        let niceDelta = current.nice &- previous.nice
        let total = userDelta + systemDelta + idleDelta + niceDelta
        guard total > 0 else { return 0 }
        let used = userDelta + systemDelta + niceDelta
        return min(100, max(0, Double(used) / Double(total) * 100))
    }

    private static func processorTelemetry(usagePercent: Double) -> ProcessorTelemetry {
        let model = sysctlString("machdep.cpu.brand_string")
            ?? sysctlString("hw.model")
            ?? "UNKNOWN PROCESSOR"
        let cores = sysctlInt("hw.ncpu") ?? ProcessInfo.processInfo.processorCount
        var load = [Double](repeating: 0, count: 3)
        let loadCount = getloadavg(&load, 3)

        return ProcessorTelemetry(
            model: model.uppercased(),
            coreCount: cores,
            usagePercent: usagePercent,
            load1: loadCount > 0 ? load[0] : 0,
            load5: loadCount > 1 ? load[1] : 0,
            load15: loadCount > 2 ? load[2] : 0
        )
    }

    private static func memoryTelemetry() -> MemoryTelemetry {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }

        let swap = swapTelemetry()

        guard result == KERN_SUCCESS else {
            return MemoryTelemetry(
                totalBytes: total,
                usedBytes: 0,
                activeBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                freeBytes: total,
                swapUsedBytes: swap.used,
                swapTotalBytes: swap.total
            )
        }

        let pageSize = UInt64(vm_kernel_page_size)
        let freeBytes = UInt64(stats.free_count) * pageSize
        let activeBytes = UInt64(stats.active_count) * pageSize
        let wiredBytes = UInt64(stats.wire_count) * pageSize
        let compressedBytes = UInt64(stats.compressor_page_count) * pageSize
        let usedBytes = min(total, activeBytes + wiredBytes + compressedBytes)

        return MemoryTelemetry(
            totalBytes: total,
            usedBytes: usedBytes,
            activeBytes: activeBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            freeBytes: freeBytes,
            swapUsedBytes: swap.used,
            swapTotalBytes: swap.total
        )
    }

    private static func swapTelemetry() -> (used: UInt64, total: UInt64) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (usage.xsu_used, usage.xsu_total)
    }

    private static func graphicsTelemetry() -> GraphicsTelemetry {
        let device = MTLCreateSystemDefaultDevice()
        let name = device?.name ?? "NO METAL DEVICE"
        let lowPower = device?.isLowPower ?? false
        let registry = sysctlString("hw.model") ?? "UNKNOWN PLATFORM"

        return GraphicsTelemetry(
            deviceName: name.uppercased(),
            coreCount: gpuCoreCount(),
            isLowPower: lowPower,
            supportsMetal: device != nil,
            registryStatus: registry.uppercased()
        )
    }

    private static func gpuCoreCount() -> Int? {
        for serviceName in ["AGXAccelerator", "IOAccelerator", "IOPCIDevice"] {
            var iterator: io_iterator_t = 0
            guard let match = IOServiceMatching(serviceName) else { continue }
            guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }

            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer { IOObjectRelease(service) }
                if let count = registryInt(service, key: "gpu-core-count") {
                    return count
                }
                service = IOIteratorNext(iterator)
            }
        }
        return nil
    }

    private static func registryInt(_ service: io_registry_entry_t, key: String) -> Int? {
        guard let value = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let intValue = value as? Int {
            return intValue
        }
        return nil
    }

    private static func platformTelemetry() -> PlatformTelemetry {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "MACOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        return PlatformTelemetry(
            hostName: (Host.current().localizedName ?? "UNKNOWN HOST").uppercased(),
            osVersion: osVersion,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            processCount: processCount()
        )
    }

    private static func processCount() -> Int {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var bufferSize = 0
        guard sysctl(&mib, u_int(mib.count), nil, &bufferSize, nil, 0) == 0,
              bufferSize > 0 else { return 0 }
        return bufferSize / MemoryLayout<kinfo_proc>.stride
    }

    private static func sysctlString(_ name: String) -> String? {
        var bufferSize = 0
        guard sysctlbyname(name, nil, &bufferSize, nil, 0) == 0, bufferSize > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: bufferSize)
        guard sysctlbyname(name, &buffer, &bufferSize, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value = 0
        var size = MemoryLayout<Int>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private struct DiskIOCumulative: Equatable {
        let readBytes: UInt64
        let writeBytes: UInt64
        let sampledAt: Date
    }

    private static func diskIOTelemetry(for volumeURL: URL, sampledAt: Date) -> DiskIOTelemetry {
        let volumeLabel = volumeURL.lastPathComponent.isEmpty
            ? volumeURL.path.uppercased()
            : volumeURL.lastPathComponent.uppercased()

        if NetworkVolume.isNetworkURL(volumeURL) {
            return DiskIOTelemetry(
                readMegabytesPerSecond: 0,
                writeMegabytesPerSecond: 0,
                isNetworkVolume: true,
                volumeLabel: volumeLabel
            )
        }

        let totals = blockStorageTotals()
        let readRate: Double
        let writeRate: Double

        if let previous = previousDiskIO {
            let elapsed = sampledAt.timeIntervalSince(previous.sampledAt)
            if elapsed > 0 {
                let readDelta = totals.read >= previous.readBytes
                    ? totals.read - previous.readBytes
                    : 0
                let writeDelta = totals.write >= previous.writeBytes
                    ? totals.write - previous.writeBytes
                    : 0
                readRate = Double(readDelta) / elapsed / 1_048_576
                writeRate = Double(writeDelta) / elapsed / 1_048_576
            } else {
                readRate = 0
                writeRate = 0
            }
        } else {
            readRate = 0
            writeRate = 0
        }

        previousDiskIO = DiskIOCumulative(
            readBytes: totals.read,
            writeBytes: totals.write,
            sampledAt: sampledAt
        )

        return DiskIOTelemetry(
            readMegabytesPerSecond: max(0, readRate),
            writeMegabytesPerSecond: max(0, writeRate),
            isNetworkVolume: false,
            volumeLabel: volumeLabel
        )
    }

    private static func blockStorageTotals() -> (read: UInt64, write: UInt64) {
        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0

        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return (0, 0)
        }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service) }
            if let stats = IORegistryEntryCreateCFProperty(
                service,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] {
                totalRead &+= ioBytes(from: stats, keys: ["Bytes (Read)", "Bytes Read"])
                totalWrite &+= ioBytes(from: stats, keys: ["Bytes (Write)", "Bytes Write"])
            }
            service = IOIteratorNext(iterator)
        }

        return (totalRead, totalWrite)
    }

    private static func ioBytes(from stats: [String: Any], keys: [String]) -> UInt64 {
        for key in keys {
            if let number = stats[key] as? NSNumber {
                return number.uint64Value
            }
        }
        return 0
    }

    private static func powerTelemetry() -> PowerTelemetry {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let thermal = thermalLabel(ProcessInfo.processInfo.thermalState)

        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [String],
              let source = sources.first,
              let description = IOPSGetPowerSourceDescription(snapshot, source as CFString)?
            .takeUnretainedValue() as? [String: Any] else {
            return PowerTelemetry(
                thermalState: thermal,
                powerSource: "AC POWER",
                batteryLevel: nil,
                lowPowerModeEnabled: lowPower
            )
        }

        let state = (description[kIOPSPowerSourceStateKey] as? String) ?? "AC Power"
        let sourceLabel = state.uppercased().contains("BATTERY") ? "BATTERY" : "AC POWER"
        let capacity = description[kIOPSCurrentCapacityKey] as? Int

        return PowerTelemetry(
            thermalState: thermal,
            powerSource: sourceLabel,
            batteryLevel: sourceLabel == "BATTERY" ? capacity : nil,
            lowPowerModeEnabled: lowPower
        )
    }

    private static func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "NOMINAL"
        case .fair: "ELEVATED"
        case .serious: "ELEVATED"
        case .critical: "CRITICAL"
        @unknown default: "UNKNOWN"
        }
    }

    private static func appFootprintTelemetry() -> AppFootprintTelemetry {
        var basic = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let basicResult = withUnsafeMutablePointer(to: &basic) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPointer, &count)
            }
        }

        var resident: UInt64 = 0
        var virtualBytes: UInt64 = 0
        if basicResult == KERN_SUCCESS {
            resident = basic.resident_size
            virtualBytes = basic.virtual_size
        }

        var taskInfo = proc_taskinfo()
        let taskSize = MemoryLayout<proc_taskinfo>.size
        let taskResult = proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &taskInfo, Int32(taskSize))

        let threads = taskResult > 0 ? Int(taskInfo.pti_threadnum) : 0
        return AppFootprintTelemetry(
            residentBytes: resident,
            virtualBytes: virtualBytes,
            openFileCount: openFileDescriptorCount(),
            threadCount: threads
        )
    }

    private static func openFileDescriptorCount() -> Int {
        let pid = getpid()
        let bytesNeeded = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytesNeeded > 0 else { return 0 }

        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(bytesNeeded),
            alignment: MemoryLayout<proc_fdinfo>.alignment
        )
        defer { buffer.deallocate() }

        let bytesRead = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer, bytesNeeded)
        guard bytesRead > 0 else { return 0 }
        return Int(bytesRead) / MemoryLayout<proc_fdinfo>.size
    }
}