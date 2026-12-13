import Foundation
import SwiftUI
import LCARSControls

struct OperationsLogEntry: Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let message: String
    let alertMode: LCARSAlertMode
    let isProcessing: Bool

    var timeLabel: String {
        timestamp.formatted(
            .dateTime
                .hour(.twoDigits(amPM: .omitted))
                .minute(.twoDigits)
                .second(.twoDigits)
        )
    }

    var channelLabel: String {
        if isProcessing, alertMode != .redAlert { return "PROC" }
        switch alertMode {
        case .redAlert: return "ALERT"
        case .yellowAlert: return "WARN"
        case .nominal: return "LOG"
        }
    }

    var textColor: Color {
        switch alertMode {
        case .redAlert: LCARS.alertRed
        case .yellowAlert: LCARS.alertYellow
        case .nominal: LCARSColors.cyan
        }
    }
}

enum OperationsLogRecorder {
    static let capacity = 10

    static func record(
        message: String,
        alertMode: LCARSAlertMode,
        processing: Bool,
        into log: inout [OperationsLogEntry]
    ) {
        if let latest = log.first,
           latest.message == message,
           latest.alertMode == alertMode,
           latest.isProcessing == processing {
            return
        }

        let entry = OperationsLogEntry(
            id: UUID(),
            timestamp: Date(),
            message: message,
            alertMode: alertMode,
            isProcessing: processing
        )
        log.insert(entry, at: 0)
        if log.count > capacity {
            log.removeLast(log.count - capacity)
        }
    }
}