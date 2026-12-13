import Foundation

struct EngineeringMetricsHistory: Equatable {
    static let sampleCapacity = 40

    var cpuPercent: [Double] = []
    var ramFraction: [Double] = []
    var volumeAvailableBytes: [Int64] = []

    mutating func append(cpu: Double, ram: Double, availableBytes: Int64? = nil) {
        cpuPercent.append(min(100, max(0, cpu)))
        ramFraction.append(min(1, max(0, ram)))
        if let availableBytes, availableBytes >= 0 {
            volumeAvailableBytes.append(availableBytes)
        }
        if cpuPercent.count > Self.sampleCapacity {
            cpuPercent.removeFirst(cpuPercent.count - Self.sampleCapacity)
        }
        if ramFraction.count > Self.sampleCapacity {
            ramFraction.removeFirst(ramFraction.count - Self.sampleCapacity)
        }
        if volumeAvailableBytes.count > Self.sampleCapacity {
            volumeAvailableBytes.removeFirst(volumeAvailableBytes.count - Self.sampleCapacity)
        }
    }

    var capacityForecast: CapacityForecast {
        guard !volumeAvailableBytes.isEmpty else { return .unknownCapacity }
        return CapacityForecastCalculator.forecast(from: volumeAvailableBytes)
    }
}